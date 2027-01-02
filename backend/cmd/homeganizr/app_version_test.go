package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/appversion"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// tooOldVersion is lower than any minimum but 0.0.0.
const tooOldVersion = "0.0.0"

// requireTooOld checks the whole refusal of an app that is too old. protocol
// is what its Upgrade header names, "" when it must have none.
func requireTooOld(t *testing.T, status int, h http.Header, body, protocol string) {
	t.Helper()
	require.Equal(t, http.StatusUpgradeRequired, status, body)
	var got gen.AppTooOld
	require.NoError(t, json.Unmarshal([]byte(body), &got), body)
	assert.Equal(t, gen.AppTooOld{
		Code: "app_too_old", Message: i18n.Render(i18n.English, i18n.ErrorAppTooOld, nil), MinimumAppVersion: appversion.Minimum,
	}, got)
	if protocol == "" {
		assert.Empty(t, h.Values("Upgrade"), "HTTP/2 forbids it, and Safari fails an answer that has it")
		assert.Empty(t, h.Values("Connection"))
	} else {
		assert.Equal(t, protocol, h.Get("Upgrade"))
		assert.Equal(t, "Upgrade", h.Get("Connection"))
	}
	assert.Empty(t, h.Values("Set-Cookie"), "no cookie is set or cleared")
}

func requireCallTooOld(t *testing.T, rec *httptest.ResponseRecorder) {
	t.Helper()
	requireTooOld(t, rec.Code, rec.Header(), rec.Body.String(), "")
}

// Before the first run and without a session, an app that is too old gets
// the refusal and not the usual answer, and its setup makes nothing.
func TestAnAppThatIsTooOldIsRefusedBeforeTheFirstRun(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	old := []string{api.HeaderAppVersion, tooOldVersion}

	requireCallTooOld(t, s.call(t, http.MethodGet, setupPath, "", old...))
	requireCallTooOld(t, s.call(t, http.MethodGet, "/api/v1/me", "", old...))
	requireCallTooOld(t, s.call(t, http.MethodPost, setupPath, adasSetup(t, testSetupCode), old...))
	assert.Zero(t, s.rows(t, "members"), "no household was set up")
	assert.Equal(t, http.StatusNoContent, s.call(t, http.MethodGet, setupPath, "").Code, "the server still waits for its first run")
}

// A signed-in member's old app changes nothing and ends nothing, even when
// the session is due for renewal or no longer valid.
func TestARefusedOldAppLeavesTheSessionAlone(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	session := s.createHousehold(t, "ada@example.com", "en")
	cookie := []string{"Cookie", cookieHeader(session)}
	old := append([]string{api.HeaderAppVersion, tooOldVersion}, cookie...)
	lastUse := func() (at string) {
		require.NoError(t, s.owner.QueryRow(t.Context(), "SELECT string_agg(last_used_at::text, ',') FROM sessions").Scan(&at))
		return at
	}
	before := lastUse()
	s.clock.Advance(2 * service.SessionRenewEvery)

	requireCallTooOld(t, s.call(t, http.MethodGet, "/api/v1/me", "", old...))
	requireCallTooOld(t, s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, old...))
	requireCallTooOld(t, s.call(t, http.MethodDelete, "/api/v1/session", "", old...))
	assert.Equal(t, before, lastUse(), "the session was not renewed")
	requireCallTooOld(t, s.call(t, http.MethodGet, "/api/v1/me", "", api.HeaderAppVersion, tooOldVersion, "Cookie", session.Name+"=not-a-session"))

	rec := s.call(t, http.MethodGet, "/api/v1/me", "", cookie...)
	require.Equal(t, http.StatusOK, rec.Code, "the session is still on")
	assert.Equal(t, gen.En, decodeMe(t, rec).Member.Language, "and nothing changed")
	assert.NotNil(t, sessionCookie(rec), "a renewal was due, and only this request made it")
}

// A header that names no version, or none that can be read, is no reason to
// refuse; nor is a version that is recent enough.
func TestOtherAppVersionsPass(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	cookie := cookieHeader(s.createHousehold(t, "ada@example.com", "en"))
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookie).Code, "no header")
	for _, version := range []string{
		appversion.Minimum, "999.0.0", "", "dev", "v0.0.0", "0.0.0-rc.1", "0.0.0+1", "0.0", "0.0.0.0", "0.0.0000000000", strings.Repeat("0", 5000),
	} {
		rec := s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookie, api.HeaderAppVersion, version)
		assert.Equal(t, http.StatusOK, rec.Code, "%.40q", version)
	}
	// The query parameter belongs to the live connection alone.
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me?app_version="+tooOldVersion, "", "Cookie", cookie).Code)
}

func TestTheLiveConnectionRefusesAnAppThatIsTooOld(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	session, cookies := s.signedUpWithDevice(t, "ada@example.com")
	const live = "/api/v1/live"
	inQuery := func(version string) string { return live + "?app_version=" + url.QueryEscape(version) }

	for name, tt := range map[string]struct {
		target string
		cookie *http.Cookie
		header string
	}{
		"query parameter":                      {inQuery(tooOldVersion), session, ""},
		"header":                               {live, session, tooOldVersion},
		"query parameter without a session":    {inQuery(tooOldVersion), nil, ""},
		"query parameter beside a good header": {inQuery(tooOldVersion), session, appversion.Minimum},
	} {
		headers := []string{api.HeaderAppVersion, tt.header}
		if tt.cookie != nil {
			headers = append(headers, "Cookie", cookies)
		}
		ws, resp, err := s.dialAt(t, tt.target, tt.cookie, headers...)
		require.Error(t, err, name)
		require.Nil(t, ws, name)
		require.NotNil(t, resp, name)
		body, err := io.ReadAll(resp.Body)
		require.NoError(t, err)
		requireTooOld(t, resp.StatusCode, resp.Header, string(body), "websocket")
	}

	for name, tt := range map[string]struct{ target, header string }{
		"good query parameter":               {inQuery(appversion.Minimum), ""},
		"good header":                        {live, appversion.Minimum},
		"query parameter without a value":    {inQuery(""), ""},
		"query parameter that is no version": {inQuery("v0.0.0-rc.1"), ""},
	} {
		_, resp, err := s.dialAt(t, tt.target, session, api.HeaderAppVersion, tt.header)
		require.NoError(t, err, name)
		assert.Equal(t, http.StatusSwitchingProtocols, resp.StatusCode, name)
	}
}

// Health tells an old app what it needs. The metrics, the agents' endpoint
// and the web app's files never look at the version.
func TestWhatNeverChecksTheAppVersion(t *testing.T) {
	t.Parallel()
	cfg := testHTTPConfig()
	cfg.MaxBodyBytes = 64 << 10
	web := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) })
	s := newStackWithWeb(t, cfg, &pinger{}, web)
	old := http.Header{api.HeaderAppVersion: {tooOldVersion}}

	rec := s.call(t, http.MethodGet, healthRoute, "", api.HeaderAppVersion, tooOldVersion)
	require.Equal(t, http.StatusOK, rec.Code)
	assert.JSONEq(t, `{"status":"ok","version":"t","minimum_app_version":"`+appversion.Minimum+`","recommended_app_version":"`+appversion.Recommended+`"}`, rec.Body.String())

	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/tasks", "", api.HeaderAppVersion, tooOldVersion).Code, "the web app")

	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/metrics", nil)
	req.Header = old.Clone()
	scraped := httptest.NewRecorder()
	newMetricsServer(t.Context(), s.metrics, cfg).Handler.ServeHTTP(scraped, req)
	assert.Equal(t, http.StatusOK, scraped.Code)

	ts := httptest.NewServer(s.public)
	t.Cleanup(ts.Close)
	client := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil)
	session, err := client.Connect(t.Context(), &sdk.StreamableClientTransport{
		Endpoint: ts.URL + "/mcp", HTTPClient: &http.Client{Transport: withHeaders{old}},
	}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })
	call, err := session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.False(t, call.IsError)
	// A household tool gets as far as the check of who calls.
	call, err = session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_me"})
	require.NoError(t, err)
	text, err := json.Marshal(call.Content)
	require.NoError(t, err)
	assert.Contains(t, string(text), "not_signed_in")
}

// withHeaders adds its headers to every request.
type withHeaders struct{ header http.Header }

func (h withHeaders) RoundTrip(r *http.Request) (*http.Response, error) {
	r = r.Clone(r.Context())
	for name, values := range h.header {
		r.Header[name] = values
	}
	return http.DefaultTransport.RoundTrip(r)
}

// The refusal comes ahead of the body limit, is recorded under its route as
// one expected refusal, and speaks the request's language.
func TestTheRefusalOfAnOldAppIsRecordedAndTranslated(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	requireCallTooOld(t, s.call(t, http.MethodPost, "/api/v1/session", strings.Repeat("x", 2048), api.HeaderAppVersion, tooOldVersion))

	assert.Contains(t, s.scrape(t), `homeganizr_http_requests_total{method="POST",route="/api/v1/session",status="426"} 1`)
	warns := s.logs.AtLevel("WARN")
	require.Len(t, warns, 1)
	assert.Equal(t, "request refused", warns[0].Message)
	assert.Equal(t, "app_too_old", warns[0].Str(observability.KeyRule))
	assert.Equal(t, "/api/v1/session", s.logs.One("request").Str(observability.KeyRoute))
	assert.Empty(t, s.logs.AtLevel("ERROR"))

	seen := map[string]bool{}
	for header, lang := range map[string]language.Tag{"en": i18n.English, "fr": i18n.French, "es": i18n.Spanish} {
		rec := s.call(t, http.MethodGet, "/api/v1/me", "", api.HeaderAppVersion, tooOldVersion, "Accept-Language", header)
		var got gen.AppTooOld
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
		assert.Equal(t, i18n.Render(lang, i18n.ErrorAppTooOld, nil), got.Message)
		seen[got.Message] = true
	}
	assert.Len(t, seen, 3, "one text per language")
}
