package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/agentsetup"
)

// askSetup asks for the setup page with a Host of the caller's choosing.
func (s appStack) askSetup(t *testing.T, method, host string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequestWithContext(t.Context(), method, agentsetup.Path, http.NoBody)
	req.Host = host
	for i := 0; i < len(headers); i += 2 {
		req.Header.Set(headers[i], headers[i+1])
	}
	rec := httptest.NewRecorder()
	s.public.ServeHTTP(rec, req)
	return rec
}

func TestTheAgentSetupPageIsTheSameForEveryCaller(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	before := s.askSetup(t, http.MethodGet, "web.example.test")
	require.Equal(t, http.StatusOK, before.Code, "no sign-in, and before the first run")

	cookie := s.createHousehold(t, "ada@example.com", "fr")
	secret := agentsAPI{s, cookie}.create(t, `{"name":"Kitchen assistant","access":"read_write"}`).Secret

	for name, headers := range map[string][]string{
		"no one":      nil,
		"a member":    {"Cookie", cookieHeader(cookie), "Accept-Language", "fr"},
		"an agent":    {"Authorization", "Bearer " + secret},
		"a bad token": {"Authorization", "Bearer hgz_nothing"},
		"another app": {"Homeganizr-App-Version", "0.0.1", "X-Forwarded-Host", "evil.example"},
	} {
		rec := s.askSetup(t, http.MethodGet, "evil.example", headers...)
		require.Equal(t, http.StatusOK, rec.Code, name)
		assert.Equal(t, before.Body.String(), rec.Body.String(), name)
		assert.Equal(t, "text/markdown; charset=utf-8", rec.Header().Get("Content-Type"), name)
		assert.Equal(t, "nosniff", rec.Header().Get("X-Content-Type-Options"), name)
		assert.Equal(t, "no-cache", rec.Header().Get("Cache-Control"), name)
		assert.Empty(t, rec.Header().Get("Set-Cookie"), name)
	}

	page := before.Body.String()
	assert.Contains(t, page, "`https://web.example.test/mcp`", "the configured address, not the request's Host")
	assert.Contains(t, page, "<https://web.example.test/me>")
	assert.Contains(t, page, "Server version: `t`")
	for _, fact := range []string{"streamable HTTP", "`Authorization: Bearer <YOUR_TOKEN>`", "Connect with OAuth", "`/.well-known/oauth-protected-resource/mcp`", "claude mcp add --transport http homeganizr https://web.example.test/mcp\n", "`not_signed_in`", "`x-api-key`", "`invalid_token`", "Batches are refused"} {
		assert.Contains(t, page, fact)
	}
	for _, private := range []string{secret, cookie.Value, "Ada", "ada@example.com", "Europe/Paris", "Kitchen assistant", "evil.example", "{{"} {
		assert.NotContains(t, page, private)
	}
}

func TestTheAgentSetupPageIsReadOnlyAndRevalidated(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	etag := s.askSetup(t, http.MethodGet, "web.example.test").Header().Get("ETag")
	require.NotEmpty(t, etag)

	again := s.askSetup(t, http.MethodGet, "web.example.test", "If-None-Match", "W/"+etag)
	assert.Equal(t, http.StatusNotModified, again.Code)

	head := s.askSetup(t, http.MethodHead, "web.example.test")
	assert.Equal(t, http.StatusOK, head.Code)
	assert.Empty(t, head.Body.String())

	post := s.askSetup(t, http.MethodPost, "web.example.test")
	assert.NotEqual(t, http.StatusOK, post.Code)
	assert.NotContains(t, post.Body.String(), "Authorization")
}

// Only a demo says so, on top of the page.
func TestTheAgentSetupPageOfADemo(t *testing.T) {
	t.Parallel()
	normal := newAppStack(t, demoConfig("")).askSetup(t, http.MethodGet, "web.example.test").Body.String()
	assert.NotContains(t, normal, "demo")
	store := newAppStack(t, demoConfig("store")).askSetup(t, http.MethodGet, "web.example.test").Body.String()
	assert.Contains(t, store, "## This server is a demo\n")
	assert.Contains(t, store, "`demo.resets_at`")
	public := newAppStack(t, demoConfig("public")).askSetup(t, http.MethodGet, "web.example.test").Body.String()
	assert.Contains(t, public, "## This server is a public demo\n")
	assert.NotContains(t, public, testPassword)
}
