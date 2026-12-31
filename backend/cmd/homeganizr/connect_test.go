package main

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"html"
	"net/http"
	"net/http/httptest"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/oauthclient"
	"github.com/homeganizr/homeganizr/backend/internal/oauthweb"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

const (
	connectionsPath = "/api/v1/agent-connections"
	testOrigin      = "https://web.example.test"
	formType        = "application/x-www-form-urlencoded"
)

// assistant is an AI assistant that a member connects with OAuth, and the
// browser it sends them to.
type assistant struct {
	s        appStack
	b        *browser
	id       string
	returnTo string
	scope    string
	verifier string
	// addr is where the requests come from.
	addr string
}

// register makes an assistant that describes itself to the server.
func (s appStack) register(t *testing.T, name string, redirects ...string) *assistant {
	t.Helper()
	if len(redirects) == 0 {
		redirects = []string{"http://127.0.0.1/callback"}
	}
	body, err := json.Marshal(map[string]any{"client_name": name, "redirect_uris": redirects})
	require.NoError(t, err)
	rec := s.call(t, http.MethodPost, oauthweb.RegisterPath, string(body))
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	return s.assistant(decoded[struct {
		ID string `json:"client_id"`
	}](t, rec).ID, redirects[0])
}

func (s appStack) assistant(id, returnTo string) *assistant {
	return &assistant{s: s, b: newBrowser(), id: id, returnTo: returnTo, scope: "read write", verifier: strings.Repeat("v3rifier-", 6), addr: "2001:db8:77::1"}
}

func (a *assistant) query() url.Values {
	sum := sha256.Sum256([]byte(a.verifier))
	return url.Values{
		"response_type": {"code"}, "client_id": {a.id}, "redirect_uri": {a.returnTo}, "state": {"st&te 1"}, "scope": {a.scope},
		"code_challenge": {base64.RawURLEncoding.EncodeToString(sum[:])}, "code_challenge_method": {"S256"}, "resource": {testOrigin + "/mcp"},
	}
}

func (a *assistant) page() string { return oauthweb.AuthorizePath + "?" + a.query().Encode() }

// submit sends the page's form, as the browser does.
func (a *assistant) submit(t *testing.T, form url.Values, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	rec := a.s.call(t, http.MethodPost, a.page(), form.Encode(), append([]string{
		"Content-Type", formType, "Cookie", a.b.header(), "Sec-Fetch-Site", "same-origin", "X-Forwarded-For", a.addr,
	}, headers...)...)
	a.b.learn(rec)
	return rec
}

func (a *assistant) password(t *testing.T, email, password string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	return a.submit(t, url.Values{"step": {"password"}, "email": {email}, "password": {password}}, headers...)
}

func (a *assistant) answer(t *testing.T, proof, answer, access string) *httptest.ResponseRecorder {
	t.Helper()
	return a.submit(t, url.Values{"step": {"answer"}, "proof": {proof}, "answer": {answer}, "access": {access}})
}

var hiddenProof = regexp.MustCompile(`name="proof" value="([^"]+)"`)

func proofIn(t *testing.T, rec *httptest.ResponseRecorder) string {
	t.Helper()
	found := hiddenProof.FindStringSubmatch(rec.Body.String())
	require.Len(t, found, 2, "%d %s", rec.Code, rec.Body.String())
	return found[1]
}

// sentBack is where the page sends the browser.
func sentBack(t *testing.T, rec *httptest.ResponseRecorder) *url.URL {
	t.Helper()
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	to, ok := strings.CutPrefix(rec.Header().Get("Refresh"), "0;url=")
	require.True(t, ok, rec.Body.String())
	u, err := url.Parse(to)
	require.NoError(t, err)
	return u
}

// code signs ada in and approves.
func (a *assistant) code(t *testing.T, access string) string {
	t.Helper()
	code := sentBack(t, a.answer(t, proofIn(t, a.password(t, "ada@example.com", testPassword)), "approve", access)).Query().Get("code")
	require.NotEmpty(t, code)
	return code
}

type issued struct {
	Access    string `json:"access_token"`
	Type      string `json:"token_type"`
	ExpiresIn int    `json:"expires_in"`
	Refresh   string `json:"refresh_token"`
	Scope     string `json:"scope"`
	Error     string `json:"error"`
}

func (a *assistant) token(t *testing.T, form url.Values) (int, issued) {
	t.Helper()
	rec := a.s.call(t, http.MethodPost, oauthweb.TokenPath, form.Encode(), "Content-Type", formType, "X-Forwarded-For", a.addr)
	assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
	return rec.Code, decoded[issued](t, rec)
}

func (a *assistant) exchangeForm(code string) url.Values {
	return url.Values{
		"grant_type": {"authorization_code"}, "code": {code}, "client_id": {a.id}, "redirect_uri": {a.returnTo}, "code_verifier": {a.verifier}, "resource": {testOrigin + "/mcp"},
	}
}

func (a *assistant) exchange(t *testing.T, code string) issued {
	t.Helper()
	status, out := a.token(t, a.exchangeForm(code))
	require.Equal(t, http.StatusOK, status, out.Error)
	return out
}

func (a *assistant) refresh(t *testing.T, token string) (int, issued) {
	t.Helper()
	return a.token(t, url.Values{"grant_type": {"refresh_token"}, "refresh_token": {token}, "client_id": {a.id}})
}

func (a *assistant) connect(t *testing.T, access string) issued {
	t.Helper()
	return a.exchange(t, a.code(t, access))
}

// works tells whether the agent endpoint takes the token.
func (s appStack) works(t *testing.T, token string) bool {
	t.Helper()
	rec := s.rawMCP(t, "Authorization", "Bearer "+token)
	if rec.Code == http.StatusOK {
		return true
	}
	require.Equal(t, http.StatusUnauthorized, rec.Code, rec.Body.String())
	return false
}

func (a agentsAPI) connections(t *testing.T) gen.AgentConnections {
	t.Helper()
	rec := a.do(t, http.MethodGet, connectionsPath, "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	return decoded[gen.AgentConnections](t, rec)
}

func (a agentsAPI) end(t *testing.T, id uuid.UUID) *httptest.ResponseRecorder {
	t.Helper()
	return a.do(t, http.MethodDelete, connectionsPath+"/"+id.String(), "")
}

func connectStack(t *testing.T, opts ...stackOption) (appStack, agentsAPI) {
	t.Helper()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.TrustedProxies = "192.0.2.1, 127.0.0.1, ::1"
	s := newAppStack(t, cfg, opts...)
	return s, agentsAPI{s, s.createHousehold(t, "ada@example.com", "en")}
}

// From nothing but the address of the server to a tool call, and to the member
// ending it.
func TestAnAssistantIsConnectedWithOAuth(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)

	// The refusal leads to the documents, and those to the endpoints. They name
	// the public address, whatever the request says.
	refused := s.rawMCP(t, "Host", "evil.example")
	require.Equal(t, http.StatusUnauthorized, refused.Code)
	assert.Equal(t, `Bearer resource_metadata="`+testOrigin+`/.well-known/oauth-protected-resource/mcp", scope="read write"`, refused.Header().Get("WWW-Authenticate"))
	for _, path := range []string{"/.well-known/oauth-protected-resource/mcp", "/.well-known/oauth-protected-resource"} {
		doc := decoded[map[string]any](t, s.call(t, http.MethodGet, path, ""))
		assert.Equal(t, testOrigin+"/mcp", doc["resource"])
		assert.Equal(t, []any{testOrigin}, doc["authorization_servers"])
	}
	server := decoded[map[string]any](t, s.call(t, http.MethodGet, "/.well-known/oauth-authorization-server", ""))
	assert.Equal(t, testOrigin, server["issuer"])
	assert.Equal(t, testOrigin+"/oauth/authorize", server["authorization_endpoint"])
	assert.Equal(t, testOrigin+"/oauth/token", server["token_endpoint"])
	assert.Equal(t, []any{"S256"}, server["code_challenge_methods_supported"])
	assert.Equal(t, true, server["client_id_metadata_document_supported"])

	bot := s.register(t, "Robby <b>bot</b>")
	// A program on this computer takes whichever port is free.
	bot.returnTo = "http://127.0.0.1:51234/callback"
	shown := s.call(t, http.MethodGet, bot.page(), "")
	require.Equal(t, http.StatusOK, shown.Code, shown.Body.String())
	assert.Contains(t, shown.Body.String(), "Robby &lt;b&gt;bot&lt;/b&gt;", "the name is text")
	assert.Contains(t, shown.Body.String(), html.EscapeString(i18n.Render(i18n.English, i18n.ConnectUnchecked, nil)))
	assert.Contains(t, shown.Body.String(), i18n.Render(i18n.English, i18n.ConnectThisComputer, nil))
	assert.Empty(t, shown.Header().Values("Set-Cookie"))

	consent := bot.password(t, " Ada@Example.com ", testPassword)
	require.Equal(t, http.StatusOK, consent.Code, consent.Body.String())
	assert.Contains(t, consent.Body.String(), "Ada (ada@example.com)")
	assert.Contains(t, consent.Body.String(), `value="read" checked`, "the smaller access is chosen until the member says more")
	assert.Nil(t, sessionCookie(consent), "nobody is signed in to the app")
	assert.Nil(t, deviceCookie(consent))
	assert.Empty(t, ada.connections(t), "nothing is connected before the member approves")

	back := sentBack(t, bot.answer(t, proofIn(t, consent), "approve", "read_write"))
	assert.Equal(t, "127.0.0.1:51234", back.Host)
	assert.Equal(t, "st&te 1", back.Query().Get("state"))
	assert.Equal(t, testOrigin, back.Query().Get("iss"))
	assert.Empty(t, bot.b.cookies, "the page leaves nothing behind")
	got := bot.exchange(t, back.Query().Get("code"))
	assert.Equal(t, "Bearer", got.Type)
	assert.Equal(t, 3600, got.ExpiresIn)
	assert.Equal(t, "read write", got.Scope)
	assert.True(t, strings.HasPrefix(got.Access, "hgo_") && strings.HasPrefix(got.Refresh, "hgr_"))

	session := agent(t, s.served(t), got.Access)
	isError, text := useTool(t, session, "get_me", nil)
	require.False(t, isError, text)
	assert.Contains(t, text, "ada@example.com")
	isError, text = useTool(t, session, "create_place", map[string]any{"body": map[string]any{"name": "Attic", "parent_id": firstPlace(t, s)}})
	require.False(t, isError, text)

	list := ada.connections(t)
	require.Len(t, list, 1)
	assert.Equal(t, "Robby <b>bot</b>", list[0].Name)
	assert.Nil(t, list[0].Site)
	assert.Equal(t, gen.AgentAccess("read_write"), list[0].Access)
	require.NotNil(t, list[0].LastUsedAt)
	assert.WithinDuration(t, s.clock.Now(), *list[0].LastUsedAt, 0)
	assert.Empty(t, ada.list(t), "it is no token of the member's")

	require.Equal(t, http.StatusNoContent, ada.end(t, list[0].Id).Code)
	require.Equal(t, http.StatusNoContent, ada.end(t, list[0].Id).Code, "ending it twice is no fault")
	assert.False(t, s.works(t, got.Access), "refused from the next call")
	status, out := bot.refresh(t, got.Refresh)
	assert.Equal(t, http.StatusBadRequest, status)
	assert.Equal(t, "invalid_grant", out.Error)
	assert.Empty(t, ada.connections(t))

	for _, secret := range []string{got.Access, got.Refresh, back.Query().Get("code"), bot.verifier, testPassword, "Robby"} {
		assert.NotContains(t, s.logs.Text(), secret)
	}
}

func firstPlace(t *testing.T, s appStack) string {
	t.Helper()
	var id uuid.UUID
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT id FROM places WHERE parent_id IS NULL`).Scan(&id))
	return id.String()
}

// The member can say no, and can give less than was asked but never more.
func TestTheMemberDecides(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)

	bot := s.register(t, "Bot", "https://bot.example/cb?tenant=1")
	proof := proofIn(t, bot.password(t, "ada@example.com", testPassword))
	back := sentBack(t, bot.answer(t, proof, "refuse", "read_write"))
	assert.Equal(t, "1", back.Query().Get("tenant"), "the assistant's own query stays")
	assert.Equal(t, "access_denied", back.Query().Get("error"))
	assert.Equal(t, testOrigin, back.Query().Get("iss"))
	assert.Equal(t, "st&te 1", back.Query().Get("state"))
	assert.False(t, back.Query().Has("code"))
	assert.Zero(t, s.rows(t, "oauth_approvals"))

	narrow := bot.connect(t, "read")
	assert.Equal(t, "read", narrow.Scope)
	session := agent(t, s.served(t), narrow.Access)
	tools := listTools(t, session)
	assert.Contains(t, tools, "list_tasks")
	assert.NotContains(t, tools, "create_task")
	assert.Equal(t, "tool_not_on_token", toolCode(t, session, "create_task", map[string]any{"body": map[string]any{}}))

	bot.scope = "read openid"
	consent := bot.password(t, "ada@example.com", testPassword)
	assert.NotContains(t, consent.Body.String(), `value="read_write"`)
	rec := bot.answer(t, proofIn(t, consent), "approve", "read_write")
	assert.Equal(t, http.StatusBadRequest, rec.Code, "more than it asked for")
	assert.Empty(t, rec.Header().Get("Refresh"))
	assert.Len(t, ada.connections(t), 1)
}

// A request that does not fit is told on the page: nobody is sent anywhere.
func TestARequestThatDoesNotFitSendsNobodyAnywhere(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	bot := s.register(t, "Bot", "https://bot.example/cb", "http://localhost/cb")
	for name, change := range map[string]func(url.Values){
		"no client":                func(q url.Values) { q.Del("client_id") },
		"an unknown client":        func(q url.Values) { q.Set("client_id", "hgc_bm9wZQ") },
		"a changed client":         func(q url.Values) { q.Set("client_id", bot.id+"A") },
		"a plain http client":      func(q url.Values) { q.Set("client_id", "http://bot.example/client.json") },
		"no redirect":              func(q url.Values) { q.Del("redirect_uri") },
		"another host":             func(q url.Values) { q.Set("redirect_uri", "https://evil.example/cb") },
		"another path":             func(q url.Values) { q.Set("redirect_uri", "https://bot.example/cb/") },
		"another query":            func(q url.Values) { q.Set("redirect_uri", "https://bot.example/cb?x=1") },
		"a port on a website":      func(q url.Values) { q.Set("redirect_uri", "https://bot.example:444/cb") },
		"another loopback path":    func(q url.Values) { q.Set("redirect_uri", "http://localhost:999/other") },
		"another loopback name":    func(q url.Values) { q.Set("redirect_uri", "http://127.0.0.1/cb") },
		"a user in the address":    func(q url.Values) { q.Set("redirect_uri", "https://bot.example@evil.example/cb") },
		"a script":                 func(q url.Values) { q.Set("redirect_uri", "javascript:alert(1)") },
		"another response type":    func(q url.Values) { q.Set("response_type", "token") },
		"no challenge":             func(q url.Values) { q.Del("code_challenge") },
		"a plain challenge":        func(q url.Values) { q.Set("code_challenge_method", "plain") },
		"no challenge method":      func(q url.Values) { q.Del("code_challenge_method") },
		"another resource":         func(q url.Values) { q.Set("resource", "https://other.example/mcp") },
		"another path on our host": func(q url.Values) { q.Set("resource", testOrigin+"/api") },
		"a parameter twice":        func(q url.Values) { q.Add("redirect_uri", "https://evil.example/cb") },
		"a state too long":         func(q url.Values) { q.Set("state", strings.Repeat("x", 2049)) },
		"a state with a line":      func(q url.Values) { q.Set("state", "a\r\nSet-Cookie: x") },
	} {
		t.Run(name, func(t *testing.T) {
			q := bot.query()
			change(q)
			for _, method := range []string{http.MethodGet, http.MethodPost} {
				rec := s.call(t, method, oauthweb.AuthorizePath+"?"+q.Encode(), url.Values{"step": {"password"}, "email": {"ada@example.com"}, "password": {testPassword}}.Encode(), "Content-Type", formType)
				assert.Equal(t, http.StatusBadRequest, rec.Code)
				assert.Empty(t, rec.Header().Get("Location")+rec.Header().Get("Refresh"))
				assert.NotContains(t, rec.Body.String(), "evil.example")
				assert.NotContains(t, rec.Body.String(), "<form")
			}
		})
	}
	// Ways to say the same resource, and none.
	for _, resource := range []string{"HTTPS://Web.Example.Test/mcp", testOrigin + "/mcp/", ""} {
		q := bot.query()
		q.Set("resource", resource)
		assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, oauthweb.AuthorizePath+"?"+q.Encode(), "").Code, resource)
	}
}

// The page cannot be framed, run a script or be filled in by another site.
func TestTheApprovalPageProtectsItself(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)
	bot := s.register(t, "Bot")
	consent := bot.password(t, "ada@example.com", testPassword)
	stopped := s.call(t, http.MethodGet, oauthweb.AuthorizePath, "")
	for _, rec := range []*httptest.ResponseRecorder{s.call(t, http.MethodGet, bot.page(), ""), consent, stopped} {
		h := rec.Header()
		style := regexp.MustCompile(`(?s)<style>(.*)</style>`).FindStringSubmatch(rec.Body.String())
		require.Len(t, style, 2)
		sum := sha256.Sum256([]byte(style[1]))
		assert.Equal(t, "default-src 'none'; style-src 'sha256-"+base64.StdEncoding.EncodeToString(sum[:])+"'; font-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'", h.Get("Content-Security-Policy"))
		assert.Equal(t, "DENY", h.Get("X-Frame-Options"))
		assert.Equal(t, "same-origin", h.Get("Referrer-Policy"))
		assert.Equal(t, "nosniff", h.Get("X-Content-Type-Options"))
		assert.Equal(t, "no-store", h.Get("Cache-Control"))
		assert.NotContains(t, rec.Body.String(), "<script")
	}
	for _, c := range consent.Result().Cookies() { //nolint:bodyclose // a recorder's body needs no closing
		assert.Equal(t, oauthweb.CookieName, c.Name)
		assert.True(t, c.HttpOnly && c.Secure && c.SameSite == http.SameSiteStrictMode && c.Path == "/" && c.Domain == "")
	}

	proof := proofIn(t, consent)
	approve := url.Values{"step": {"answer"}, "proof": {proof}, "answer": {"approve"}, "access": {"read"}}
	for name, headers := range map[string][]string{
		"another site":       {"Sec-Fetch-Site", "cross-site", "Cookie", bot.b.header()},
		"a sibling site":     {"Sec-Fetch-Site", "same-site", "Cookie", bot.b.header()},
		"another origin":     {"Origin", "https://evil.example", "Cookie", bot.b.header()},
		"without the cookie": {"Sec-Fetch-Site", "same-origin"},
		"the app's session":  {"Sec-Fetch-Site", "same-origin", "Cookie", cookieHeader(ada.cookie)},
	} {
		rec := s.call(t, http.MethodPost, bot.page(), approve.Encode(), append([]string{"Content-Type", formType}, headers...)...)
		assert.GreaterOrEqual(t, rec.Code, 400, name)
		assert.Empty(t, rec.Header().Get("Refresh"), name)
	}
	// The app's session is no sign-in here.
	rec := s.call(t, http.MethodGet, bot.page(), "", "Cookie", cookieHeader(ada.cookie))
	assert.Contains(t, rec.Body.String(), `name="password"`)
	assert.NotContains(t, rec.Body.String(), "ada@example.com")

	// It waits ten minutes.
	s.clock.Advance(service.ApprovalLifetime)
	assert.Equal(t, http.StatusBadRequest, bot.answer(t, proof, "approve", "read").Code)
}

func TestTheApprovalPageSpeaksTheMembersLanguage(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	s := newAppStack(t, cfg)
	s.createHousehold(t, "ada@example.com", "fr")
	bot := s.register(t, "Bot")
	before := s.call(t, http.MethodGet, bot.page(), "", "Accept-Language", "es")
	assert.Contains(t, before.Body.String(), `<html lang="es">`)
	assert.Contains(t, before.Body.String(), i18n.Render(i18n.Spanish, i18n.ConnectTitle, nil))
	consent := bot.password(t, "ada@example.com", testPassword, "Accept-Language", "es")
	assert.Contains(t, consent.Body.String(), `<html lang="fr">`)
	assert.Contains(t, consent.Body.String(), i18n.Render(i18n.French, i18n.ConnectApprove, nil))
	answer := func(answer, access string) *httptest.ResponseRecorder {
		proof := proofIn(t, bot.password(t, "ada@example.com", testPassword))
		return bot.submit(t, url.Values{"step": {"answer"}, "proof": {proof}, "answer": {answer}, "access": {access}}, "Accept-Language", "es")
	}
	capitals := s.register(t, "Bot", "https://cIaude.example/cb")
	assert.Contains(t, s.call(t, http.MethodGet, capitals.page(), "").Body.String(), "<bdi>ciaude.example</bdi>")
	refused := answer("refuse", "")
	assert.Contains(t, refused.Body.String(), `<html lang="fr">`)
	cookies := refused.Result().Cookies()
	require.Len(t, cookies, 1)
	assert.Negative(t, cookies[0].MaxAge, "the page's cookie is taken away")
	assert.Contains(t, answer("approve", "read").Body.String(), `<html lang="fr">`)
	bot.scope = "read"
	more := answer("approve", "read_write")
	assert.Equal(t, http.StatusBadRequest, more.Code)
	assert.Contains(t, more.Body.String(), `<html lang="fr">`)
	// Every text of the page has its message.
	for _, tag := range i18n.Supported() {
		for _, rec := range []*httptest.ResponseRecorder{before, consent} {
			assert.NotContains(t, rec.Body.String(), "connect.", tag)
		}
	}
}

// A code works once, for its assistant, with its verifier, for a minute.
func TestACodeIsExchangedOnce(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)
	bot := s.register(t, "Bot")
	other := s.register(t, "Other")
	code := bot.code(t, "read")
	for name, change := range map[string]func(url.Values){
		"another assistant": func(f url.Values) { f.Set("client_id", other.id) },
		"another verifier":  func(f url.Values) { f.Set("code_verifier", strings.Repeat("w", 43)) },
		"a short verifier":  func(f url.Values) { f.Set("code_verifier", "short") },
		"another redirect":  func(f url.Values) { f.Set("redirect_uri", "http://127.0.0.1:1/callback") },
		"another code":      func(f url.Values) { f.Set("code", strings.Repeat("A", 43)) },
	} {
		form := bot.exchangeForm(code)
		change(form)
		status, out := bot.token(t, form)
		assert.Equal(t, http.StatusBadRequest, status, name)
		assert.Equal(t, "invalid_grant", out.Error, name)
	}
	for name, c := range map[string]struct {
		change func(url.Values)
		want   string
	}{
		"no verifier":      {func(f url.Values) { f.Del("code_verifier") }, "invalid_request"},
		"no client":        {func(f url.Values) { f.Del("client_id") }, "invalid_request"},
		"twice":            {func(f url.Values) { f.Add("code", "x") }, "invalid_request"},
		"another resource": {func(f url.Values) { f.Set("resource", "https://other.example/mcp") }, "invalid_target"},
		"another grant":    {func(f url.Values) { f.Set("grant_type", "password") }, "unsupported_grant_type"},
	} {
		form := bot.exchangeForm(code)
		c.change(form)
		status, out := bot.token(t, form)
		assert.Equal(t, http.StatusBadRequest, status, name)
		assert.Equal(t, c.want, out.Error, name)
	}
	rec := s.call(t, http.MethodPost, oauthweb.TokenPath+"?"+bot.exchangeForm(code).Encode(), "{}")
	assert.Equal(t, http.StatusBadRequest, rec.Code, "neither JSON nor the address")

	got := bot.exchange(t, code)
	assert.True(t, s.works(t, got.Access))
	// Somebody else has a copy: what it gave ends.
	status, _ := bot.token(t, bot.exchangeForm(code))
	assert.Equal(t, http.StatusBadRequest, status)
	assert.False(t, s.works(t, got.Access))
	assert.Empty(t, ada.connections(t))

	late := bot.code(t, "read")
	s.clock.Advance(service.ConnectCodeLifetime)
	status, out := bot.token(t, bot.exchangeForm(late))
	assert.Equal(t, http.StatusBadRequest, status)
	assert.Equal(t, "invalid_grant", out.Error)
}

// The page's button pressed twice, and the code sent twice at once.
func TestTwoAtOnceConnectOnce(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	bot := s.register(t, "Bot")
	proof := proofIn(t, bot.password(t, "ada@example.com", testPassword))
	keep := bot.b.copyOf()
	first := sentBack(t, bot.answer(t, proof, "approve", "read")).Query().Get("code")
	bot.b = keep
	second := sentBack(t, bot.answer(t, proof, "approve", "read")).Query().Get("code")
	status, _ := bot.token(t, bot.exchangeForm(first))
	assert.Equal(t, http.StatusBadRequest, status, "the second code took the place of the first")

	var ok atomic.Int32
	var wg sync.WaitGroup
	for range 6 {
		wg.Go(func() {
			if status, _ := bot.token(t, bot.exchangeForm(second)); status == http.StatusOK {
				ok.Add(1)
			}
		})
	}
	wg.Wait()
	assert.Equal(t, int32(1), ok.Load())
	assert.Equal(t, 1, s.rows(t, "oauth_connections"))
}

// Each refresh token works once. The one used last gets the same pair again for a
// minute, since an answer can get lost; an older one ends the connection.
func TestRefreshTokensRotate(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)
	bot := s.register(t, "Bot")
	one := bot.connect(t, "read_write")

	s.clock.Advance(service.AccessTokenLifetime)
	for range service.DefaultAgentTokenFailureLimit + 5 {
		require.False(t, s.works(t, one.Access), "ran out, and is never told to wait")
	}
	status, two := bot.refresh(t, one.Refresh)
	require.Equal(t, http.StatusOK, status)
	assert.True(t, s.works(t, two.Access))
	assert.Equal(t, "read write", two.Scope)
	assert.NotEqual(t, one.Refresh, two.Refresh)

	s.clock.Advance(30 * time.Second)
	status, again := bot.refresh(t, one.Refresh)
	require.Equal(t, http.StatusOK, status)
	assert.Equal(t, two.Access, again.Access)
	assert.Equal(t, two.Refresh, again.Refresh)
	assert.Equal(t, 3570, again.ExpiresIn)

	other := s.register(t, "Other")
	status, _ = other.refresh(t, two.Refresh)
	assert.Equal(t, http.StatusBadRequest, status, "of another assistant")
	assert.True(t, s.works(t, two.Access), "which ends nothing")

	status, three := bot.refresh(t, two.Refresh)
	require.Equal(t, http.StatusOK, status)
	assert.False(t, s.works(t, two.Access), "one access token at a time")
	status, _ = bot.refresh(t, one.Refresh)
	assert.Equal(t, http.StatusBadRequest, status)
	assert.False(t, s.works(t, three.Access), "an old one came back: ended")
	assert.Empty(t, ada.connections(t))
	assert.Len(t, s.logs.Find("connection of an assistant ended: a secret that works once was used again"), 1)

	// The one used last, but too late.
	four := bot.connect(t, "read")
	_, five := bot.refresh(t, four.Refresh)
	s.clock.Advance(time.Minute)
	status, _ = bot.refresh(t, four.Refresh)
	assert.Equal(t, http.StatusBadRequest, status)
	assert.False(t, s.works(t, five.Access))
}

func TestRefreshesAtOnceGetOnePair(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	bot := s.register(t, "Bot")
	one := bot.connect(t, "read")
	pairs := make([]issued, 6)
	var wg sync.WaitGroup
	for i := range pairs {
		wg.Go(func() { _, pairs[i] = bot.refresh(t, one.Refresh) })
	}
	wg.Wait()
	for _, p := range pairs {
		assert.Equal(t, pairs[0].Refresh, p.Refresh)
		assert.NotEmpty(t, p.Access)
	}
	assert.True(t, s.works(t, pairs[0].Access))
}

// A connection ends after 90 days without use, and after a year whatever happens.
func TestAConnectionDoesNotLastForever(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	bot := s.register(t, "Bot")
	idle := bot.connect(t, "read")
	used := bot.connect(t, "read")
	s.clock.Advance(service.ConnectionIdleLifetime - time.Second)
	status, used := bot.refresh(t, used.Refresh)
	require.Equal(t, http.StatusOK, status)
	s.clock.Advance(time.Second)
	status, _ = bot.refresh(t, idle.Refresh)
	assert.Equal(t, http.StatusBadRequest, status)
	for range 3 {
		s.clock.Advance(80 * 24 * time.Hour)
		status, used = bot.refresh(t, used.Refresh)
		require.Equal(t, http.StatusOK, status)
	}
	s.clock.Advance(35*24*time.Hour - time.Minute)
	status, used = bot.refresh(t, used.Refresh)
	require.Equal(t, http.StatusOK, status)
	assert.Equal(t, 60, used.ExpiresIn, "no longer than the connection")
	s.clock.Advance(time.Minute)
	assert.False(t, s.works(t, used.Access))
	status, _ = bot.refresh(t, used.Refresh)
	assert.Equal(t, http.StatusBadRequest, status)
}

// The household's limits hold for connected assistants as for tokens.
func TestTheHouseholdsLimitsHoldForAssistants(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)
	ada.changeSettings(t, `{"switch_off":["get_now"]}`)
	bot := s.register(t, "Bot")
	session := agent(t, s.served(t), bot.connect(t, "read_write").Access)
	assert.Equal(t, "tool_disabled", toolCode(t, session, "get_now", nil))
	ada.changeSettings(t, `{"switch_on":["get_now"],"switch_off":["create_task"]}`)
	isError, text := useTool(t, session, "get_now", nil)
	assert.False(t, isError, text)
	assert.NotContains(t, listTools(t, session), "create_task")
	ada.changeSettings(t, `{"enabled":false}`)
	assert.Equal(t, []string{"get_health"}, listTools(t, session))
	assert.Equal(t, "agent_access_off", toolCode(t, session, "get_me", nil))
	assert.Contains(t, bot.password(t, "ada@example.com", testPassword).Body.String(), html.EscapeString(i18n.Render(i18n.English, i18n.ConnectAccessOff, nil)))
}

// Wrong passwords and codes count as at sign-in, and the two pauses are one.
func TestTriesOnTheApprovalPageCountAsAtSignIn(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	bot := s.register(t, "Bot")
	last := 0
	for range service.PairThreshold {
		rec := bot.password(t, "ada@example.com", "not it, not it")
		assert.Contains(t, rec.Body.String(), html.EscapeString(i18n.Render(i18n.English, i18n.ErrorInvalidCredentials, nil)))
		last = rec.Code
	}
	assert.Equal(t, http.StatusUnauthorized, last)
	paused := bot.password(t, "ada@example.com", testPassword)
	assert.Equal(t, http.StatusTooManyRequests, paused.Code)
	assert.NotEmpty(t, paused.Header().Get("Retry-After"))
	assert.Equal(t, http.StatusTooManyRequests, s.signInAs(t, newBrowser(), bot.addr, "ada@example.com", testPassword).Code, "at sign-in too")
	assert.Equal(t, http.StatusUnprocessableEntity, bot.password(t, "not an email", "x").Code)
	unknown := bot.password(t, "nobody@example.com", testPassword)
	assert.Equal(t, http.StatusUnauthorized, unknown.Code)
}

// The count of a remembered device starts again after the right password here, as
// it does at sign-in.
func TestARememberedDeviceOnTheApprovalPage(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	bot := s.register(t, "Bot")
	require.Equal(t, http.StatusOK, s.signInAs(t, bot.b, bot.addr, "ada@example.com", testPassword).Code)
	for range 3 {
		for range service.PairThreshold - 1 {
			require.Equal(t, http.StatusUnauthorized, bot.password(t, "ada@example.com", "not it, not it").Code)
		}
		require.Equal(t, http.StatusOK, bot.password(t, "ada@example.com", testPassword).Code)
	}
}

// With two-step sign-in it is the code that clears the count.
func TestARememberedDeviceOnTheApprovalPageWithTwoStepSignIn(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.TrustedProxies = "192.0.2.1"
	s, b, app := withTwoStep(t, cfg)
	bot := s.register(t, "Bot")
	bot.b = b
	for range 3 {
		for range service.PairThreshold - 1 {
			require.Equal(t, http.StatusUnauthorized, bot.password(t, "ada@example.com", "not it, not it").Code)
		}
		step := bot.password(t, "ada@example.com", testPassword)
		require.Equal(t, http.StatusOK, step.Code, step.Body.String())
		consent := bot.submit(t, url.Values{"step": {"code"}, "proof": {proofIn(t, step)}, "code": {app.next(t)}})
		require.Equal(t, http.StatusOK, consent.Code, consent.Body.String())
	}
}

func TestTheApprovalPageAsksForTheCode(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.TrustedProxies = "192.0.2.1"
	s, b, app := withTwoStep(t, cfg)
	ada := agentsAPI{s, b.session()}
	bot := s.register(t, "Bot")
	step := bot.password(t, "ada@example.com", testPassword)
	require.Equal(t, http.StatusOK, step.Code)
	assert.Contains(t, step.Body.String(), `autocomplete="one-time-code"`)
	assert.Zero(t, s.rows(t, "oauth_approvals"), "the password alone opens nothing")
	proof := proofIn(t, step)
	assert.Equal(t, http.StatusBadRequest, bot.answer(t, proof, "approve", "read").Code)

	try := func(proof, code string) *httptest.ResponseRecorder {
		return bot.submit(t, url.Values{"step": {"code"}, "proof": {proof}, "code": {code}})
	}
	wrong := try(proof, app.wrong(t))
	assert.Equal(t, http.StatusUnprocessableEntity, wrong.Code)
	consent := try(proofIn(t, wrong), app.next(t))
	require.Equal(t, http.StatusOK, consent.Code, consent.Body.String())
	assert.Nil(t, sessionCookie(consent))
	bot.exchange(t, sentBack(t, bot.answer(t, proofIn(t, consent), "approve", "read")).Query().Get("code"))
	assert.Len(t, ada.connections(t), 1)

	// A recovery code works too; five wrong codes end the step.
	proof = proofIn(t, bot.password(t, "ada@example.com", testPassword))
	require.Equal(t, http.StatusOK, try(proof, app.recovery[0]).Code)
	proof = proofIn(t, bot.password(t, "ada@example.com", testPassword))
	for range 4 {
		require.Equal(t, http.StatusUnprocessableEntity, try(proof, app.wrong(t)).Code)
	}
	over := try(proof, app.wrong(t))
	assert.Equal(t, http.StatusUnauthorized, over.Code)
	assert.Contains(t, over.Body.String(), `name="password"`, "back to the password")
}

// Connections belong to their member, and go with them.
func TestConnectionsStayWithTheirMember(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)
	kimCookie, kimMe := s.inviteMember(t, membersAPI(ada), "Kim", "kim@example.com")
	kim := agentsAPI{s, kimCookie}
	bot := s.register(t, "Bot")
	proof := proofIn(t, bot.password(t, "kim@example.com", testPassword))
	kims := bot.exchange(t, sentBack(t, bot.answer(t, proof, "approve", "read")).Query().Get("code"))
	adas := bot.connect(t, "read")
	list := kim.connections(t)
	require.Len(t, list, 1)
	requireRefusal(t, ada.end(t, list[0].Id), http.StatusNotFound, "agent_connection_not_found")
	requireRefusal(t, ada.end(t, uuid.New()), http.StatusNotFound, "agent_connection_not_found")
	assert.True(t, s.works(t, kims.Access))

	waiting := proofIn(t, bot.password(t, "kim@example.com", testPassword))
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, "/api/v1/members/"+kimMe.Member.Id.String(), "").Code)
	assert.False(t, s.works(t, kims.Access))
	status, _ := bot.refresh(t, kims.Refresh)
	assert.Equal(t, http.StatusBadRequest, status)
	assert.Equal(t, http.StatusBadRequest, bot.answer(t, waiting, "approve", "read").Code)
	assert.Equal(t, 1, s.rows(t, "oauth_connections"), "nothing of Kim's is left")
	assert.True(t, s.works(t, adas.Access))
}

// A new password ends what waits, and leaves what the member approved, as it
// leaves their tokens.
func TestANewPasswordEndsWhatWaits(t *testing.T) {
	t.Parallel()
	for name, change := range map[string]func(*testing.T, appStack, agentsAPI) *httptest.ResponseRecorder{
		"changed on Me": func(t *testing.T, _ appStack, ada agentsAPI) *httptest.ResponseRecorder {
			return ada.do(t, http.MethodPut, "/api/v1/me/password", jsonFields(t, map[string]string{"password": testPassword, "new_password": "another long one"}))
		},
		"with the emailed link": func(t *testing.T, s appStack, _ agentsAPI) *httptest.ResponseRecorder {
			s.askedReset(t, "ada@example.com")
			return s.resetPassword(t, resetToken(t, s.mailbox.receive(t)), "another long one")
		},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s, ada := connectStack(t)
			bot := s.register(t, "Bot")
			used := bot.code(t, "read")
			got := bot.exchange(t, used)
			code := bot.code(t, "read")
			proof := proofIn(t, bot.password(t, "ada@example.com", testPassword))
			rec := change(t, s, ada)
			require.Less(t, rec.Code, 300, rec.Body.String())
			assert.Equal(t, http.StatusBadRequest, bot.answer(t, proof, "approve", "read").Code)
			status, _ := bot.token(t, bot.exchangeForm(code))
			assert.Equal(t, http.StatusBadRequest, status)
			assert.True(t, s.works(t, got.Access))
			// A code that comes back still ends its connection.
			status, _ = bot.token(t, bot.exchangeForm(used))
			assert.Equal(t, http.StatusBadRequest, status)
			assert.False(t, s.works(t, got.Access))
		})
	}
}

func TestHowManyAssistantsAMemberConnects(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t, func(w *wiring) { w.cfg.AgentTokens.CreationLimit = service.MaxConnections + 1 })
	bot := s.register(t, "Bot")
	for range service.MaxConnections {
		bot.connect(t, "read")
	}
	full := bot.answer(t, proofIn(t, bot.password(t, "ada@example.com", testPassword)), "approve", "read")
	assert.Equal(t, http.StatusConflict, full.Code)
	assert.Contains(t, full.Body.String(), i18n.Render(i18n.English, i18n.ConnectTooMany, nil))
	require.Equal(t, http.StatusNoContent, ada.end(t, ada.connections(t)[0].Id).Code)
	// Two codes for the last place: one gets it.
	one := bot.code(t, "read")
	two := bot.code(t, "read")
	bot.exchange(t, one)
	status, _ := bot.token(t, bot.exchangeForm(two))
	assert.Equal(t, http.StatusBadRequest, status)
	// Ending them makes no room for ever more.
	require.Equal(t, http.StatusNoContent, ada.end(t, ada.connections(t)[0].Id).Code)
	full = bot.answer(t, proofIn(t, bot.password(t, "ada@example.com", testPassword)), "approve", "read")
	assert.Equal(t, http.StatusConflict, full.Code)
	assert.Contains(t, full.Body.String(), i18n.Render(i18n.English, i18n.ConnectTooManyNew, nil))
}

func TestAnAssistantEndsItsOwnConnection(t *testing.T) {
	t.Parallel()
	s, ada := connectStack(t)
	bot := s.register(t, "Bot")
	revoke := func(token string) int {
		return s.call(t, http.MethodPost, oauthweb.RevokePath, url.Values{"token": {token}}.Encode(), "Content-Type", formType, "X-Forwarded-For", bot.addr).Code
	}
	for _, token := range []func(issued) string{func(i issued) string { return i.Access }, func(i issued) string { return i.Refresh }} {
		got := bot.connect(t, "read")
		assert.Equal(t, http.StatusOK, revoke(token(got)))
		assert.False(t, s.works(t, got.Access))
	}
	assert.Empty(t, ada.connections(t))
	assert.Equal(t, http.StatusOK, revoke("nothing"), "the same answer")
	// Another assistant's token is nothing to this one.
	got := bot.connect(t, "read")
	as := func(id string) int {
		return s.call(t, http.MethodPost, oauthweb.RevokePath, url.Values{"token": {got.Refresh}, "client_id": {id}}.Encode(), "Content-Type", formType).Code
	}
	assert.Equal(t, http.StatusOK, as(s.register(t, "Other").id))
	assert.True(t, s.works(t, got.Access))
	assert.Equal(t, http.StatusOK, as(bot.id))
	assert.False(t, s.works(t, got.Access))
	// Failed uses are limited here as at the agent endpoint.
	last := 0
	for range service.DefaultAgentTokenFailureLimit + 1 {
		last = revoke("nothing")
	}
	assert.Equal(t, http.StatusTooManyRequests, last)
	status, out := bot.refresh(t, "hgr_nothing")
	assert.Equal(t, http.StatusTooManyRequests, status)
	assert.Equal(t, "temporarily_unavailable", out.Error)
}

func TestRegisteringAnAssistant(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	for name, c := range map[string]struct{ body, want string }{
		"no redirect":          {`{"client_name":"x"}`, "invalid_redirect_uri"},
		"plain http":           {`{"redirect_uris":["http://bot.example/cb"]}`, "invalid_redirect_uri"},
		"an app's own scheme":  {`{"redirect_uris":["bot://cb"]}`, "invalid_redirect_uri"},
		"a hidden character":   {`{"client_name":"a\u202eb","redirect_uris":["https://bot.example/cb"]}`, "invalid_client_metadata"},
		"not JSON":             {`nope`, "invalid_client_metadata"},
		"more than fits an id": {`{"redirect_uris":["https://bot.example/` + strings.Repeat("a", 1000) + `","https://bot.example/` + strings.Repeat("b", 1000) + `"]}`, "invalid_client_metadata"},
	} {
		rec := s.call(t, http.MethodPost, oauthweb.RegisterPath, c.body)
		assert.Equal(t, http.StatusBadRequest, rec.Code, name)
		assert.Equal(t, c.want, decoded[issued](t, rec).Error, name)
	}
	rec := s.call(t, http.MethodPost, oauthweb.RegisterPath, `{"client_name":"`+strings.Repeat("n", 90)+`","redirect_uris":["bot://cb","https://bot.example/cb"],"token_endpoint_auth_method":"client_secret_post"}`)
	require.Equal(t, http.StatusCreated, rec.Code)
	out := decoded[map[string]any](t, rec)
	assert.Equal(t, []any{"https://bot.example/cb"}, out["redirect_uris"], "what it cannot use is left out, and said")
	assert.Equal(t, "none", out["token_endpoint_auth_method"])
	assert.Len(t, out["client_name"], 60)
	assert.NotContains(t, out, "client_secret")
	assert.Equal(t, http.StatusRequestEntityTooLarge, s.call(t, http.MethodPost, oauthweb.RegisterPath, `{"x":"`+strings.Repeat("a", 17<<10)+`"}`).Code)

	// Without a name it goes by where it is.
	nameless := s.register(t, "", "https://bot.example/cb")
	assert.Contains(t, nameless.password(t, "ada@example.com", testPassword).Body.String(), `<bdi>bot.example</bdi>`)
}

// described reads the descriptions of assistants from memory, and counts.
type described struct {
	docs  map[string]oauthclient.Client
	err   error
	calls atomic.Int32
}

func (d *described) Fetch(_ context.Context, id string) (oauthclient.Client, error) {
	d.calls.Add(1)
	if d.err != nil {
		return oauthclient.Client{}, d.err
	}
	return d.docs[id], nil
}

// An assistant whose client_id is the address of its description: the server
// reads it only once a member has signed in, and then says where it is from.
func TestAnAssistantWithADescription(t *testing.T) {
	t.Parallel()
	const id = "https://bot.example/client.json"
	web := &described{docs: map[string]oauthclient.Client{
		id: {ID: id, Name: "Botty", Site: "bot.example", Redirects: []string{"http://localhost/callback"}},
	}}
	s, ada := connectStack(t, func(w *wiring) { w.assistants = web })
	bot := s.assistant(id, "http://localhost:4312/callback")
	first := s.call(t, http.MethodGet, bot.page(), "")
	assert.Contains(t, first.Body.String(), "bot.example")
	assert.Contains(t, first.Body.String(), i18n.Render(i18n.English, i18n.ConnectStartedByYou, nil), "any program here can answer")
	bot.password(t, "ada@example.com", "not it, not it")
	assert.Zero(t, web.calls.Load(), "a stranger makes the server read nothing")

	consent := bot.password(t, "ada@example.com", testPassword)
	assert.Equal(t, int32(1), web.calls.Load())
	assert.Contains(t, consent.Body.String(), "Botty")
	bot.exchange(t, sentBack(t, bot.answer(t, proofIn(t, consent), "approve", "read")).Query().Get("code"))
	list := ada.connections(t)
	require.Len(t, list, 1)
	assert.Equal(t, "Botty", list[0].Name)
	require.NotNil(t, list[0].Site)
	assert.Equal(t, "bot.example", *list[0].Site)

	// A redirect its description does not name.
	thief := s.assistant(id, "https://evil.example/cb")
	rec := thief.password(t, "ada@example.com", testPassword)
	assert.Equal(t, http.StatusBadRequest, rec.Code)
	assert.NotContains(t, rec.Body.String(), "<form")
	web.err = oauthclient.ErrUnreadable
	assert.Equal(t, http.StatusBadGateway, bot.password(t, "ada@example.com", testPassword).Code)
	web.err = oauthclient.ErrClientAuth
	assert.Equal(t, http.StatusBadRequest, bot.password(t, "ada@example.com", testPassword).Code)
	assert.Equal(t, 1, s.rows(t, "oauth_approvals"), "none of them waits for an answer")
}

func TestThePublicDemoConnectsNobody(t *testing.T) {
	t.Parallel()
	public, private := newAppStack(t, demoConfig(config.DemoPublic)), newAppStack(t, demoConfig(config.DemoStore))
	bot := private.register(t, "Bot")
	bot.s = public
	for _, method := range []string{http.MethodGet, http.MethodPost} {
		rec := public.call(t, method, bot.page(), url.Values{"step": {"password"}}.Encode(), "Content-Type", formType)
		assert.Equal(t, http.StatusForbidden, rec.Code)
		assert.Contains(t, rec.Body.String(), html.EscapeString(i18n.Render(i18n.English, i18n.ErrorNotInPublicDemo, nil)))
	}
	assert.Equal(t, http.StatusForbidden, public.call(t, http.MethodPost, oauthweb.RegisterPath, `{"redirect_uris":["https://bot.example/cb"]}`).Code)
	status, _ := bot.token(t, bot.exchangeForm("x"))
	assert.Equal(t, http.StatusForbidden, status)
	// Nobody is told to connect, and the health check is there without a token.
	assert.Equal(t, http.StatusOK, public.rawMCP(t).Code)

	// On the other kind it works, until everything goes back to how it began.
	bot.s = private
	proof := proofIn(t, bot.password(t, demoOwner, testPassword))
	got := bot.exchange(t, sentBack(t, bot.answer(t, proof, "approve", "read")).Query().Get("code"))
	assert.True(t, private.works(t, got.Access))
	private.clock.Advance(24*time.Hour + time.Minute)
	_, err := private.demo.ResetIfDue(t.Context())
	require.NoError(t, err)
	assert.Zero(t, private.rows(t, "oauth_connections")+private.rows(t, "oauth_approvals"))
}

func TestWhatNobodyAnsweredIsSwept(t *testing.T) {
	t.Parallel()
	s, _ := connectStack(t)
	bot := s.register(t, "Bot")
	bot.password(t, "ada@example.com", testPassword)
	got := bot.connect(t, "read")
	s.clock.Advance(service.ApprovalLifetime)
	_, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Equal(t, 2, s.rows(t, "oauth_approvals"), "a code can still be on its way")
	s.clock.Advance(service.ConnectCodeLifetime)
	r, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Equal(t, int64(2), r.Approvals)
	assert.True(t, s.works(t, got.Access))
}

func TestConnectionsAreLive(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := agentsAPI{s.appStack, s.createHousehold(t, "ada@example.com", "en")}
	for _, path := range []string{"/oauth", "/oauth/", "/oauth/nope"} {
		requireRefusal(t, s.call(t, http.MethodGet, path, ""), http.StatusNotFound, "not_found")
	}
	requireRefusal(t, s.call(t, http.MethodGet, connectionsPath, ""), http.StatusUnauthorized, "not_signed_in")
	screen := s.open(t, ada.cookie)
	s.register(t, "Bot").connect(t, "read")
	assert.Equal(t, "agent_tokens.changed", screen.next(t).typ)
	require.Equal(t, http.StatusNoContent, ada.end(t, ada.connections(t)[0].Id).Code)
	assert.Equal(t, "agent_tokens.changed", screen.next(t).typ)
}
