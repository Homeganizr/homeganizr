package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"testing/fstest"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/agentsetup"
	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/webui"
)

const testIndex = "<!doctype html><title>the page</title>"

func newWebStack(t *testing.T) stack {
	t.Helper()
	web, err := webui.New(fstest.MapFS{
		"index.html":         {Data: []byte(testIndex)},
		"assets/app-1a2b.js": {Data: []byte("console.log('app')")},
		"favicon.svg":        {Data: []byte("<svg/>")},

		"fallback_fonts/notosans/v42/o-0.woff2": {Data: []byte("wOF2")},
	}, http.HandlerFunc(api.NotFound))
	require.NoError(t, err)
	return newStackWithWeb(t, testHTTPConfig(), &pinger{}, web)
}

func TestWebClientRoutesAnswerThePage(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	for _, target := range []string{"/", "/rooms/abc", "/rooms/abc/", "/house", "/assetsx", "/api-assets/app", "/apix", "/mcpx", "/API/v1/health"} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			rec := s.do(t, method, target, "")
			assert.Equal(t, http.StatusOK, rec.Code, method+" "+target)
			assert.Equal(t, "no-cache", rec.Header().Get("Cache-Control"), method+" "+target)
			assert.Equal(t, "text/html; charset=utf-8", rec.Header().Get("Content-Type"))
			assert.NotEmpty(t, rec.Header().Get("X-Request-Id"), "the page goes through the same middleware")
			if method == http.MethodGet {
				assert.Equal(t, testIndex, rec.Body.String())
			}
		}
	}
}

func TestWebNeverAnswersInsideTheAPIOrMCPNamespaces(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	for _, target := range []string{
		"/api", "/api/", "/api/v1/missing", "/api/v1/rooms/abc/nowhere", "/api/index.html", "/api/%2e%2e/rooms", "/api/../rooms",
		"/mcp/", "/mcp/anything", "/mcp/index.html", "/mcp/%2e%2e/rooms",
	} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			rec := s.do(t, method, target, "")
			assert.Equal(t, http.StatusNotFound, rec.Code, method+" "+target)
			assert.NotContains(t, rec.Body.String(), "the page", target)
			if method == http.MethodGet {
				assert.JSONEq(t, `{"code":"not_found","message":"no such path"}`, rec.Body.String(), target)
				assert.Equal(t, "application/json", rec.Header().Get("Content-Type"), target)
			}
		}
	}
	// Under /api, the API's own refusal is no-store, as without a web app.
	assert.Equal(t, "no-store", s.do(t, http.MethodGet, "/api/v1/missing", "").Header().Get("Cache-Control"))
}

func TestWebLeavesRealAPIRoutesToTheAPI(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	rec := s.do(t, http.MethodGet, healthRoute, "")
	assert.Equal(t, http.StatusOK, rec.Code)
	assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
	assert.Contains(t, rec.Header().Get("Content-Type"), "application/json")
	assert.NotContains(t, rec.Body.String(), "the page")
	// The contract has no HEAD for it: the API says so, the page does not answer.
	head := s.do(t, http.MethodHead, healthRoute, "")
	assert.Equal(t, http.StatusMethodNotAllowed, head.Code)
	assert.NotContains(t, head.Body.String(), "the page")
	// The MCP endpoint is its own route: a GET is the SDK's answer, not the page.
	assert.NotContains(t, s.do(t, http.MethodGet, "/mcp", "").Body.String(), "the page")
	// The API still refuses a method it does not have.
	assert.Equal(t, http.StatusMethodNotAllowed, s.do(t, http.MethodPost, healthRoute, "").Code)
}

func TestWebCacheHeaders(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	for target, cache := range map[string]string{
		"/assets/app-1a2b.js": "no-cache",
		"/index.html":         "no-cache",
		"/":                   "no-cache",
		"/favicon.svg":        "no-cache",

		"/fallback_fonts/notosans/v42/o-0.woff2": "public, max-age=31536000, immutable",
		// The API's answers are private: kept nowhere, never the web's rule.
		healthRoute:       "no-store",
		"/api/v1/missing": "no-store",
		"/api/v1/now":     "no-store",
	} {
		assert.Equal(t, cache, s.do(t, http.MethodGet, target, "").Header().Get("Cache-Control"), target)
	}
}

func TestWebAnswersOnlyReads(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	for _, method := range []string{http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete, http.MethodOptions, "BREW"} {
		for _, target := range []string{"/", "/rooms/abc", "/assets/app-1a2b.js", "/favicon.svg"} {
			rec := s.do(t, method, target, "")
			assert.Contains(t, []int{http.StatusNotFound, http.StatusMethodNotAllowed}, rec.Code, method+" "+target)
			assert.NotContains(t, rec.Body.String(), "the page", method+" "+target)
		}
	}
}

func TestWebNeverReadsOutsideItsFiles(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	for _, target := range []string{"/../", "/%2e%2e/", "/assets/../index.html", "//", `/assets\app-1a2b.js`, "/.env", "/assets%2f..%2findex.html"} {
		req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
		req.URL.Path, req.URL.RawPath = rawPath(t, target)
		rec := httptest.NewRecorder()
		s.public.ServeHTTP(rec, req)
		assert.Equal(t, http.StatusNotFound, rec.Code, target)
		assert.NotContains(t, rec.Body.String(), "the page", target)
	}
}

func rawPath(t *testing.T, target string) (string, string) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodGet, "http://x"+target, nil)
	require.NoError(t, err)
	return req.URL.Path, req.URL.RawPath
}

// A binary built without the web app serves the API alone: every path
// outside it is the API's not-found, as before.
func TestWithoutAWebAppNonAPIPathsAreNotFound(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	assert.Equal(t, http.StatusOK, s.do(t, http.MethodGet, healthRoute, "").Code)
	for _, target := range []string{"/", "/rooms/abc", "/assets/app.js", "/index.html"} {
		rec := s.do(t, http.MethodGet, target, "")
		assert.Equal(t, http.StatusNotFound, rec.Code, target)
		assert.JSONEq(t, `{"code":"not_found","message":"no such path"}`, rec.Body.String(), target)
	}
}

// A missing file, and a directory of the build itself, are the API's
// not-found: never the page, never a listing, and not kept by a cache.
func TestWebDirectoriesAndMissingFilesAreNotFound(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	for _, target := range []string{"/assets", "/assets/", "/assets/missing.js", "/assets/app-OLD.js", "/main.dart.js", "/rooms/a.b"} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			rec := s.do(t, method, target, "")
			assert.Equal(t, http.StatusNotFound, rec.Code, method+" "+target)
			assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"), method+" "+target)
			assert.NotContains(t, rec.Body.String(), "the page", target)
			assert.NotContains(t, rec.Body.String(), "app-1a2b.js", target)
			if method == http.MethodGet {
				assert.JSONEq(t, `{"code":"not_found","message":"no such path"}`, rec.Body.String(), target)
			}
		}
	}
}

// Pages and files are recorded under their own route label, not "unmatched",
// and a success is logged at Debug like the health check. A failure keeps
// its level, and a path that matches nothing outside the web app keeps its
// label.
func TestWebRequestsHaveTheirOwnRouteAndLogLevel(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	s.do(t, http.MethodGet, "/rooms/abc", "")
	s.do(t, http.MethodGet, "/assets/app-1a2b.js", "")
	s.do(t, http.MethodHead, "/favicon.svg", "")
	s.do(t, http.MethodGet, "/assets/missing.js", "")
	s.do(t, http.MethodGet, "/api/v1/missing", "")

	out := s.scrape(t)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="GET",route="web",status="200"} 2`)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="HEAD",route="web",status="200"} 1`)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="GET",route="web",status="404"} 1`)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="GET",route="unmatched",status="404"} 1`, "an unknown API path is still unmatched")
	assert.NotContains(t, out, `route="unmatched",status="200"`)

	lines := s.logs.Find("request")
	require.Len(t, lines, 5)
	for _, i := range []int{0, 1, 2} {
		assert.Equal(t, "DEBUG", lines[i].Level, "a page or file served is logged at Debug")
		assert.Equal(t, observability.RouteWeb, lines[i].Str(observability.KeyRoute))
	}
	assert.Equal(t, "INFO", lines[3].Level, "a failure keeps its level")
	assert.Equal(t, observability.RouteWeb, lines[3].Str(observability.KeyRoute))
	assert.Equal(t, "INFO", lines[4].Level)
	assert.Equal(t, "unmatched", lines[4].Str(observability.KeyRoute))
	assert.NotContains(t, s.logs.Text(), "/rooms/abc", "never the raw path")
}

func TestTheAgentSetupPageComesBeforeTheWebApp(t *testing.T) {
	t.Parallel()
	s := newWebStack(t)
	rec := s.do(t, http.MethodGet, agentsetup.Path, "")
	assert.Equal(t, http.StatusOK, rec.Code)
	assert.Equal(t, "text/markdown; charset=utf-8", rec.Header().Get("Content-Type"))
}
