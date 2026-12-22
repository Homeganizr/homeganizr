package webui_test

import (
	"bufio"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"testing"
	"testing/fstest"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/webui"
)

const (
	indexBody  = "<!doctype html><title>the page</title>"
	assetBody  = "console.log('app')"
	secretBody = "SECRET-OUTSIDE-THE-WEB-ROOT"
)

func site() fstest.MapFS {
	return fstest.MapFS{
		"index.html":           {Data: []byte(indexBody)},
		"assets/app-1a2b.js":   {Data: []byte(assetBody)},
		"assets/app-1a2b.css":  {Data: []byte("body{}")},
		"assets/font-9f.woff2": {Data: []byte("wOF2....")},
		"favicon.svg":          {Data: []byte("<svg/>")},
		"robots.txt":           {Data: []byte("User-agent: *")},
		".gitkeep":             {Data: []byte("")},
		".env":                 {Data: []byte("TOKEN=hidden")},
		"assets/.hidden":       {Data: []byte("hidden")},
		".git/config":          {Data: []byte("hidden")},
	}
}

func newHandler(t *testing.T) http.Handler {
	t.Helper()
	h, err := webui.New(site(), http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		http.Error(w, "custom not found", http.StatusNotFound)
	}))
	require.NoError(t, err)
	return h
}

func do(t *testing.T, h http.Handler, method, target string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), method, target, nil))
	return rec
}

func TestAClientRouteAnswersTheIndexPage(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{"/", "/rooms/abc", "/rooms/abc/", "/assetsx", "/some/deep/route", "/index.html", "/api-assets/app.js", "/rooms/a.b"} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			t.Run(method+" "+target, func(t *testing.T) {
				rec := do(t, h, method, target)
				assert.Equal(t, http.StatusOK, rec.Code)
				assert.Equal(t, "text/html; charset=utf-8", rec.Header().Get("Content-Type"))
				assert.Equal(t, fmt.Sprint(len(indexBody)), rec.Header().Get("Content-Length"))
				if method == http.MethodGet {
					assert.Equal(t, indexBody, rec.Body.String())
				} else {
					assert.Empty(t, rec.Body.String())
				}
			})
		}
	}
}

func TestCacheHeaders(t *testing.T) {
	h := newHandler(t)
	for _, tt := range []struct{ target, cache string }{
		{"/assets/app-1a2b.js", "public, max-age=31536000, immutable"},
		{"/assets/app-1a2b.css", "public, max-age=31536000, immutable"},
		{"/assets/font-9f.woff2", "public, max-age=31536000, immutable"},
		{"/", "no-store"},
		{"/index.html", "no-store"},
		{"/rooms/abc", "no-store"},
		{"/favicon.svg", "no-cache"},
		{"/robots.txt", "no-cache"},
	} {
		t.Run(tt.target, func(t *testing.T) {
			rec := do(t, h, http.MethodGet, tt.target)
			assert.Equal(t, http.StatusOK, rec.Code)
			assert.Equal(t, tt.cache, rec.Header().Get("Cache-Control"))
			assert.Equal(t, "nosniff", rec.Header().Get("X-Content-Type-Options"))
		})
	}
}

func TestFilesAreServedWithTheirType(t *testing.T) {
	h := newHandler(t)
	for target, want := range map[string]string{
		"/assets/app-1a2b.js":   "text/javascript; charset=utf-8",
		"/assets/app-1a2b.css":  "text/css; charset=utf-8",
		"/assets/font-9f.woff2": "font/woff2",
		"/favicon.svg":          "image/svg+xml",
		"/robots.txt":           "text/plain; charset=utf-8",
	} {
		rec := do(t, h, http.MethodGet, target)
		assert.Equal(t, want, rec.Header().Get("Content-Type"), target)
	}
	assert.Equal(t, assetBody, do(t, h, http.MethodGet, "/assets/app-1a2b.js").Body.String())
}

func TestTheIndexPageIsNotFramedAndKeepsItsAddress(t *testing.T) {
	rec := do(t, newHandler(t), http.MethodGet, "/rooms/abc")
	assert.Equal(t, "DENY", rec.Header().Get("X-Frame-Options"))
	assert.Equal(t, "no-referrer", rec.Header().Get("Referrer-Policy"))
}

func TestAssetsAreRevalidatedWithTheirTag(t *testing.T) {
	h := newHandler(t)
	first := do(t, h, http.MethodGet, "/assets/app-1a2b.js")
	etag := first.Header().Get("ETag")
	require.NotEmpty(t, etag)

	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/assets/app-1a2b.js", nil)
	req.Header.Set("If-None-Match", etag)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusNotModified, rec.Code)
	assert.Empty(t, do(t, h, http.MethodGet, "/").Header().Get("ETag"), "the page is never cached")
}

func TestAMissingAssetIsNotTheIndexPage(t *testing.T) {
	h := newHandler(t)
	// The directory itself is as missing as a file in it: no page, no listing.
	for _, target := range []string{"/assets/app-OLD.js", "/assets", "/assets/", "/assets/sub/", "/assets/missing.js"} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			rec := do(t, h, method, target)
			assert.Equal(t, http.StatusNotFound, rec.Code, method+" "+target)
			assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"), "a proxy must not keep the failure: "+target)
			assert.NotContains(t, rec.Body.String(), "the page", target)
			assert.NotContains(t, rec.Body.String(), "app-1a2b.js", target)
			if method == http.MethodGet {
				assert.Equal(t, "custom not found\n", rec.Body.String(), target)
			}
		}
	}
}

func TestOnlyReadsAreServed(t *testing.T) {
	h := newHandler(t)
	for _, method := range []string{http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete, http.MethodOptions, "BREW"} {
		for _, target := range []string{"/", "/rooms/abc", "/assets/app-1a2b.js"} {
			rec := do(t, h, method, target)
			assert.Equal(t, http.StatusMethodNotAllowed, rec.Code, method+" "+target)
			assert.Equal(t, "GET, HEAD", rec.Header().Get("Allow"))
			assert.NotContains(t, rec.Body.String(), "the page")
		}
	}
}

func TestDotFilesAreNeverServedNorListed(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{"/.env", "/.gitkeep", "/.git/config", "/assets/.hidden", "/.well-known/x", "/rooms/.secret"} {
		rec := do(t, h, http.MethodGet, target)
		assert.Equal(t, http.StatusNotFound, rec.Code, target)
		assert.NotContains(t, rec.Body.String(), "hidden")
		assert.NotContains(t, rec.Body.String(), "TOKEN")
	}
}

func TestPathsThatCouldClimbOutAreRefused(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{
		"/..", "/../", "/../index.html", "/../../etc/passwd", "/assets/../index.html", "/assets/../../x",
		"/%2e%2e/", "/%2e%2e/index.html", "/%2E%2E/%2E%2E/etc/passwd", "/assets/%2e%2e/index.html", "/.%2e/x",
		"/assets%2f..%2findex.html", "/assets%2Fapp-1a2b.js", "/..%2f..%2fetc%2fpasswd", "/assets%5capp-1a2b.js",
		"//", "//index.html", "/assets//app-1a2b.js", "/./index.html", "/assets/./app-1a2b.js",
		`/assets\app-1a2b.js`, `/..\index.html`, `/%5c..%5cindex.html`, "/assets/app-1a2b.js%00", "/%00", "/a%0ab",
	} {
		t.Run(target, func(t *testing.T) {
			req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
			u, err := url.ParseRequestURI(target)
			require.NoError(t, err)
			req.URL = u
			req.RequestURI = target
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)
			assert.Equal(t, http.StatusNotFound, rec.Code)
			assert.NotContains(t, rec.Body.String(), "the page")
			assert.NotContains(t, rec.Body.String(), "console.log")
		})
	}
}

// A real server over a real directory with a secret next to the web root,
// asked with the request line written by hand so that no client cleans it.
func TestNothingOutsideTheWebRootIsReadOverTheWire(t *testing.T) {
	parent := t.TempDir()
	root := filepath.Join(parent, "web")
	require.NoError(t, os.MkdirAll(filepath.Join(root, "assets"), 0o750))
	require.NoError(t, os.WriteFile(filepath.Join(parent, "secret.txt"), []byte(secretBody), 0o600))
	require.NoError(t, os.WriteFile(filepath.Join(root, "index.html"), []byte(indexBody), 0o600))
	require.NoError(t, os.WriteFile(filepath.Join(root, "assets", "app-1.js"), []byte(assetBody), 0o600))

	h, err := webui.New(os.DirFS(root), nil)
	require.NoError(t, err)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)

	for _, target := range []string{
		"/../secret.txt", "/%2e%2e/secret.txt", "/assets/../../secret.txt", "/assets/%2e%2e/%2e%2e/secret.txt",
		"/..%2fsecret.txt", "/assets%2f..%2f..%2fsecret.txt", "//secret.txt", `/..\secret.txt`, "/%5c..%5csecret.txt",
		"/./../secret.txt", "/assets/..;/..;/secret.txt", "/../web/index.html",
	} {
		status, body := rawGet(t, srv.Listener.Addr().String(), target)
		assert.NotContains(t, body, secretBody, target)
		assert.NotEqual(t, http.StatusOK, status, target)
	}
	// A directory is the page or nothing, never a listing.
	for _, target := range []string{"/assets", "/assets/", "/web", "/."} {
		_, body := rawGet(t, srv.Listener.Addr().String(), target)
		assert.NotContains(t, body, "app-1.js", target)
		assert.NotContains(t, body, "<pre>", target)
	}
	status, body := rawGet(t, srv.Listener.Addr().String(), "/assets/app-1.js")
	assert.Equal(t, http.StatusOK, status)
	assert.Equal(t, assetBody, body)
}

func rawGet(t *testing.T, addr, target string) (int, string) {
	t.Helper()
	conn, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", addr)
	require.NoError(t, err)
	defer func() { _ = conn.Close() }()
	_, err = fmt.Fprintf(conn, "GET %s HTTP/1.1\r\nHost: example.test\r\nConnection: close\r\n\r\n", target)
	require.NoError(t, err)
	res, err := http.ReadResponse(bufio.NewReader(conn), nil)
	require.NoError(t, err)
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	return res.StatusCode, string(b)
}

func TestWithoutAnIndexThereIsNoWebApp(t *testing.T) {
	for name, fsys := range map[string]fstest.MapFS{
		"empty":             {},
		"only the keeper":   {".gitkeep": {Data: nil}},
		"an index in a sub": {"sub/index.html": {Data: []byte(indexBody)}},
		"an index dotfile":  {".index.html": {Data: []byte(indexBody)}},
	} {
		t.Run(name, func(t *testing.T) {
			h, err := webui.New(fsys, nil)
			assert.ErrorIs(t, err, webui.ErrNoIndex)
			assert.Nil(t, h)
		})
	}
}

// Whether the checkout has run the web build or not, the embedded files
// either serve a page or say there is none: they never fail. Where the build
// runs (the image's Go stage) HOMEGANIZR_REQUIRE_WEB=1 turns "none" into a
// failure, so that a wrong embed directive or a copy to the wrong folder
// cannot pass: the real embed must serve the real page and a real asset.
func TestEmbeddedFiles(t *testing.T) {
	required := os.Getenv("HOMEGANIZR_REQUIRE_WEB") == "1"
	h, err := webui.Embedded(nil)
	if err != nil {
		require.ErrorIs(t, err, webui.ErrNoIndex)
		require.False(t, required, "HOMEGANIZR_REQUIRE_WEB=1 and no index.html is embedded: the web build was not copied into internal/webui/dist")
		return
	}
	rec := do(t, h, http.MethodGet, "/rooms/abc")
	assert.Equal(t, http.StatusOK, rec.Code)
	assert.Contains(t, rec.Body.String(), "<html", "the embedded index is a page")
	assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))

	// The page's own script is served, as an asset.
	m := regexp.MustCompile(`/assets/[^"]+\.js`).FindString(rec.Body.String())
	require.NotEmpty(t, m, "the page loads a script from /assets/")
	asset := do(t, h, http.MethodGet, m)
	assert.Equal(t, http.StatusOK, asset.Code)
	assert.Equal(t, "public, max-age=31536000, immutable", asset.Header().Get("Cache-Control"))
	assert.Equal(t, "text/javascript; charset=utf-8", asset.Header().Get("Content-Type"))
	assert.Equal(t, http.StatusNotFound, do(t, h, http.MethodGet, "/assets/").Code)
}
