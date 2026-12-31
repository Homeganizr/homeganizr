package api

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// waitError is a refusal with a wait, as service.TooManyError is.
type waitError struct{ d time.Duration }

func (e waitError) Error() string       { return "wait" }
func (e waitError) Wait() time.Duration { return e.d }

// tokens accepts the token "good", asks "busy" to wait, fails on "boom",
// and records what it was given.
type tokens struct {
	id                      auth.Identity
	token, address, network string
	calls                   int
}

func (f *tokens) AuthenticateToken(_ context.Context, token, address, network string) (auth.Identity, error) {
	f.calls++
	f.token, f.address, f.network = token, address, network
	switch token {
	case "good":
		return f.id, nil
	case "busy":
		return auth.Identity{}, waitError{d: 1500 * time.Millisecond}
	case "boom":
		return auth.Identity{}, errors.New("db down")
	}
	return auth.Identity{}, auth.ErrNotSignedIn
}

// nobody is the challenge of a server that connects nobody.
func nobody(string) string { return "" }

// gated serves the gate in front of a handler that records its context, the
// client address resolved as clientaddr does.
func gated(t *testing.T, a TokenAuthenticator) (http.Handler, *seen) {
	t.Helper()
	s := &seen{}
	h := AgentTokenGate(a, nobody)(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		s.ctx = r.Context()
		w.WriteHeader(http.StatusNoContent)
	}))
	return clientaddr.New(nil).Middleware(h), s
}

func mcpRequest(t *testing.T, authorization ...string) *http.Request {
	t.Helper()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/mcp", nil)
	req.RemoteAddr = "[2001:db8:1:2:3::4]:5555"
	for _, v := range authorization {
		req.Header.Add("Authorization", v)
	}
	return req
}

func TestTheGateLetsAnonymousRequestsThrough(t *testing.T) {
	f := &tokens{}
	h, s := gated(t, f)
	rec := send(t, h, mcpRequest(t))
	assert.Equal(t, http.StatusNoContent, rec.Code)
	assert.Zero(t, f.calls, "no token, nothing looked up")
	_, ok := auth.From(s.ctx)
	assert.False(t, ok)
	_, found := AgentTokenCarrier{}.Read(httptest.NewRequestWithContext(s.ctx, http.MethodGet, "/", nil))
	assert.False(t, found)
}

// An accepted token: the request goes on as the member, in their
// language, and the carrier finds the token for the pipeline.
func TestTheGateAcceptsAToken(t *testing.T) {
	id := auth.Identity{MemberID: uuid.New(), Language: "es", Agent: &auth.AgentGrant{TokenID: uuid.New()}}
	f := &tokens{id: id}
	h, s := gated(t, f)
	for _, header := range []string{"Bearer good", "bearer good", "BEARER  good "} {
		rec := send(t, h, mcpRequest(t, header))
		require.Equal(t, http.StatusNoContent, rec.Code, header)
		assert.Equal(t, "good", f.token, header)
	}
	assert.Equal(t, "2001:db8:1:2::/64", f.address, "limited by its /64")
	assert.Equal(t, "2001:db8:1::/48", f.network)
	got, ok := auth.From(s.ctx)
	require.True(t, ok)
	assert.Equal(t, id.MemberID, got.MemberID)
	assert.Equal(t, i18n.Spanish, i18n.Language(s.ctx))
	proof, found := AgentTokenCarrier{}.Read(httptest.NewRequestWithContext(s.ctx, http.MethodGet, "/", nil))
	require.True(t, found)
	assert.Equal(t, auth.Proof{Kind: auth.KindAgentToken, Value: "good"}, proof)
}

// Every token that identifies nobody gets the same answer, whatever was
// wrong with it; the token is never echoed.
func TestTheGateRefusesBadTokensAlike(t *testing.T) {
	f := &tokens{}
	h, s := gated(t, f)
	var first string
	for name, headers := range map[string][]string{
		"unknown":     {"Bearer nope"},
		"empty":       {"Bearer "},
		"no scheme":   {"good"},
		"basic":       {"Basic Z29vZA=="},
		"two headers": {"Bearer good", "Bearer good"},
	} {
		rec := send(t, h, mcpRequest(t, headers...))
		require.Equal(t, http.StatusUnauthorized, rec.Code, name)
		assert.Equal(t, `Bearer error="invalid_token"`, rec.Header().Get("WWW-Authenticate"), name)
		var e gen.Error
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e), name)
		assert.Equal(t, "invalid_token", e.Code, name)
		assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorInvalidToken, nil), e.Message, name)
		if first == "" {
			first = rec.Body.String()
		}
		assert.Equal(t, first, rec.Body.String(), "%s: one answer for every case", name)
		assert.NotContains(t, rec.Body.String(), "nope")
		if name != "unknown" {
			assert.Equal(t, "", f.token, "%s: a malformed header is looked up as no token, and counted", name)
		}
	}
	assert.Nil(t, s.ctx, "the endpoint was never reached")
}

func TestTheGateAsksToWaitOrFails(t *testing.T) {
	f := &tokens{}
	h, s := gated(t, f)
	rec := send(t, h, mcpRequest(t, "Bearer busy"))
	assert.Equal(t, http.StatusTooManyRequests, rec.Code)
	assert.Equal(t, "2", rec.Header().Get("Retry-After"), "rounded up to whole seconds")
	var e gen.Error
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e))
	assert.Equal(t, "too_many_requests", e.Code)

	rec = send(t, h, mcpRequest(t, "Bearer boom"))
	assert.Equal(t, http.StatusInternalServerError, rec.Code)
	assert.NotContains(t, rec.Body.String(), "db down")
	assert.Nil(t, s.ctx)
}

// The pipeline's carrier reads no header: an API request with a valid token
// in Authorization is nobody's.
func TestTheAPINeverReadsTheAuthorizationHeader(t *testing.T) {
	id := auth.Identity{MemberID: uuid.New()}
	h, s := authPipeline(t, fakeAuth{id: id}, NewSessionCookie(true, 0), AgentTokenCarrier{})
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/secret", nil)
	req.Header.Set("Authorization", "Bearer good")
	rec := send(t, h, req)
	assert.Equal(t, http.StatusUnauthorized, rec.Code)
	var e gen.Error
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e))
	assert.Equal(t, "not_signed_in", e.Code)
	assert.Nil(t, s.ctx)

	// A request the gate accepted carries the token in its context: the
	// carrier finds it there (a tool call's request is built from it).
	ctx := context.WithValue(t.Context(), agentTokenKey{}, "good")
	rec = send(t, h, httptest.NewRequestWithContext(ctx, http.MethodGet, "/secret", nil))
	assert.Equal(t, http.StatusNoContent, rec.Code)
}

// An identity that came from an access token is used only on an operation
// offered to agents: on one marked x-mcp: false the request is nobody's,
// even if a token reached it.
func TestATokenIdentityOnlyServesAgentOperations(t *testing.T) {
	id := auth.Identity{MemberID: uuid.New(), Agent: &auth.AgentGrant{TokenID: uuid.New()}}
	h, s := authPipeline(t, fakeAuth{id: id}, AgentTokenCarrier{})
	ctx := context.WithValue(t.Context(), agentTokenKey{}, "good")
	rec := send(t, h, httptest.NewRequestWithContext(ctx, http.MethodGet, "/private", nil))
	assert.Equal(t, http.StatusUnauthorized, rec.Code)
	var e gen.Error
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e))
	assert.Equal(t, "not_signed_in", e.Code)
	assert.Nil(t, s.ctx)

	rec = send(t, h, httptest.NewRequestWithContext(ctx, http.MethodGet, "/secret", nil))
	assert.Equal(t, http.StatusNoContent, rec.Code, "an operation offered to agents takes it")
	got, ok := auth.From(s.ctx)
	require.True(t, ok)
	assert.Equal(t, id.MemberID, got.MemberID)

	// A session is not concerned: x-mcp: false operations are the app's.
	h, _ = authPipeline(t, fakeAuth{id: auth.Identity{MemberID: uuid.New()}}, NewSessionCookie(true, 0))
	rec = send(t, h, withSession(t, http.MethodGet, "/private", "good"))
	assert.Equal(t, http.StatusNoContent, rec.Code)
}

// Behind the real gate, whose identity the request already carries: an
// operation not offered to agents never sees it, secured or not, and
// whether or not the authentication step runs for it.
func TestTheGatesIdentityNeverReachesAnOperationNotOfferedToAgents(t *testing.T) {
	id := auth.Identity{MemberID: uuid.New(), Agent: &auth.AgentGrant{TokenID: uuid.New()}}
	p, s := authPipeline(t, fakeAuth{id: id}, AgentTokenCarrier{})
	h := clientaddr.New(nil).Middleware(AgentTokenGate(&tokens{id: id}, nobody)(p))
	get := func(target string) *httptest.ResponseRecorder {
		t.Helper()
		s.ctx = nil
		req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, target, nil)
		req.Header.Set("Authorization", "Bearer good")
		return send(t, h, req)
	}
	require.Equal(t, http.StatusNoContent, get("/secret").Code)
	got, ok := auth.From(s.ctx)
	require.True(t, ok, "an operation offered to agents acts as the token's member")
	assert.Equal(t, id.MemberID, got.MemberID)

	assert.Equal(t, http.StatusUnauthorized, get("/private").Code, "secured")
	for _, target := range []string{"/private-open", "/private-ignoring"} {
		require.Equal(t, http.StatusNoContent, get(target).Code, target)
		_, ok := auth.From(s.ctx)
		assert.False(t, ok, "%s: no identity", target)
	}
}

// Without a token an assistant is told where to ask for access, and only a call
// of the health check goes on, its body whole.
func TestTheGateTellsWhereToAskForAccess(t *testing.T) {
	challenge := func(problem string) string { return "Bearer " + problem }
	health := `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_health"}}`
	for name, c := range map[string]struct {
		method, body, authorization string
		want                        int
		challenge                   string
	}{
		"initialize":       {method: http.MethodPost, body: `{"jsonrpc":"2.0","id":1,"method":"initialize"}`, want: http.StatusUnauthorized, challenge: "Bearer "},
		"list the tools":   {method: http.MethodPost, body: `{"jsonrpc":"2.0","id":1,"method":"tools/list"}`, want: http.StatusUnauthorized, challenge: "Bearer "},
		"another tool":     {method: http.MethodPost, body: strings.Replace(health, "get_health", "get_home", 1), want: http.StatusUnauthorized, challenge: "Bearer "},
		"no body":          {method: http.MethodPost, want: http.StatusUnauthorized, challenge: "Bearer "},
		"a GET":            {method: http.MethodGet, body: health, want: http.StatusUnauthorized, challenge: "Bearer "},
		"too long to look": {method: http.MethodPost, body: health + strings.Repeat(" ", maxPublicCall), want: http.StatusUnauthorized, challenge: "Bearer "},
		"the health check": {method: http.MethodPost, body: health, want: http.StatusOK},
		"a bad token":      {method: http.MethodPost, body: health, authorization: "Bearer bad", want: http.StatusUnauthorized, challenge: "Bearer invalid_token"},
	} {
		t.Run(name, func(t *testing.T) {
			h := AgentTokenGate(&tokens{}, challenge)(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				_, _ = io.Copy(w, r.Body)
			}))
			r := httptest.NewRequestWithContext(t.Context(), c.method, "/mcp", strings.NewReader(c.body))
			if c.authorization != "" {
				r.Header.Set("Authorization", c.authorization)
			}
			rec := send(t, h, r)
			assert.Equal(t, c.want, rec.Code)
			assert.Equal(t, c.challenge, rec.Header().Get("WWW-Authenticate"))
			if c.want == http.StatusOK {
				assert.Equal(t, c.body, rec.Body.String())
			}
		})
	}
}
