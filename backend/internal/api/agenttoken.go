package api

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"

	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

// Access tokens (docs/product.md, "Agent access") reach the server one way
// only: an Authorization: Bearer header on a request to the agent endpoint
// (/mcp). AgentTokenGate reads it there, before any MCP message, and
// AgentTokenCarrier hands the accepted token to the pipeline for each tool
// call. The HTTP API never reads the header: its requests never pass the
// gate, so the carrier never finds a token in them. The session cookie does
// not reach the pipeline from the agent endpoint either: a tool call's
// request carries no header (mcp.Tool).

// TokenAuthenticator identifies the member behind a token presented to the
// agent endpoint from a client address (clientaddr.Key) and its wider network
// (clientaddr.NetworkKey). It returns auth.ErrNotSignedIn for a token that
// identifies nobody, whatever the reason, and an error with a Wait method
// (service.TooManyError) when the address must wait.
type TokenAuthenticator interface {
	AuthenticateToken(ctx context.Context, token, address, network string) (auth.Identity, error)
}

// codeInvalidToken answers a request to the agent endpoint whose token
// identifies nobody.
const codeInvalidToken = "invalid_token"

// codeTooManyRequests answers a request that must wait.
const codeTooManyRequests = "too_many_requests"

// maxPublicCall is the longest request that is read to see whether it is a call
// of a public tool.
const maxPublicCall = 4 << 10

// AgentTokenGate authenticates a request to the agent endpoint.
//
// challenge returns the WWW-Authenticate value of a refusal, which tells an
// assistant where to ask a member for access (OAuth, internal/oauthweb); it takes
// the error code to name, or "". Where it returns "", nobody can be connected (a
// public demo).
//
// Without an Authorization header the request is answered 401 with that
// challenge, which is how an assistant that knows only the address learns the
// way. Two requests go on as nobody's instead: a call of a public tool (the
// health check), and every one where nobody can be connected; the tools that are
// not public are then refused one by one.
//
// With the header, the token must identify a member, or the request is answered
// 401 with one fixed answer, whether the token is
// malformed, unknown, expired or revoked, or its member gone; an address
// that failed too often is answered 429 with Retry-After. An accepted
// request goes on as the member (auth.With), the token kept for the
// pipeline's carrier.
//
// The token itself is never logged nor answered.
func AgentTokenGate(a TokenAuthenticator, challenge func(problem string) string) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			values := r.Header.Values("Authorization")
			ctx := r.Context()
			if len(values) == 0 {
				value := challenge("")
				if value == "" || callsPublicTool(r) {
					next.ServeHTTP(w, r)
					return
				}
				observability.Refused(ctx, http.StatusUnauthorized, codeNotSignedIn, "", i18n.Render(i18n.English, i18n.ErrorNotSignedIn, nil))
				w.Header().Set("WWW-Authenticate", value)
				writeJSONError(w, http.StatusUnauthorized, codeNotSignedIn, i18n.RenderContext(ctx, i18n.ErrorNotSignedIn, nil))
				return
			}
			token := ""
			if len(values) == 1 {
				token = bearer(values[0])
			}
			addr := clientaddr.From(ctx)
			id, err := a.AuthenticateToken(ctx, token, clientaddr.Key(addr), clientaddr.NetworkKey(addr))
			var waiting interface{ Wait() time.Duration }
			switch {
			case errors.Is(err, auth.ErrNotSignedIn):
				// Logged, throttled, where the failure is counted.
				value := challenge(codeInvalidToken)
				if value == "" {
					value = `Bearer error="invalid_token"`
				}
				w.Header().Set("WWW-Authenticate", value)
				writeJSONError(w, http.StatusUnauthorized, codeInvalidToken, i18n.RenderContext(ctx, i18n.ErrorInvalidToken, nil))
				return
			case errors.As(err, &waiting):
				w.Header().Set("Retry-After", strconv.Itoa(retrySeconds(waiting.Wait())))
				writeJSONError(w, http.StatusTooManyRequests, codeTooManyRequests, i18n.RenderContext(ctx, i18n.ErrorTooManyRequests, nil))
				return
			case err != nil:
				if deadlinePassed(ctx) {
					writeTimeout(ctx, w, err)
					return
				}
				if clientGone(ctx) {
					writeClientGone(ctx, w, err)
					return
				}
				observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "identifying the agent failed", observability.Err(err))
				writeJSONError(w, http.StatusInternalServerError, "internal", i18n.RenderContext(ctx, i18n.ErrorInternalUnexpected, nil))
				return
			}
			ctx = auth.With(ctx, id)
			if tag, err := language.Parse(id.Language); err == nil {
				ctx = i18n.WithLanguage(ctx, tag)
			}
			ctx = context.WithValue(ctx, agentTokenKey{}, token)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}

// callsPublicTool tells whether the request is a call of a public tool, and
// leaves its body to be read again. A body that is not one small JSON object is
// none.
func callsPublicTool(r *http.Request) bool {
	if r.Method != http.MethodPost || r.Body == nil || r.ContentLength > maxPublicCall {
		return false
	}
	body := r.Body
	start, err := io.ReadAll(io.LimitReader(body, maxPublicCall+1))
	r.Body = struct {
		io.Reader
		io.Closer
	}{io.MultiReader(bytes.NewReader(start), body), body}
	if err != nil || len(start) > maxPublicCall {
		return false
	}
	var message struct {
		Method string `json:"method"`
		Params struct {
			Name string `json:"name"`
		} `json:"params"`
	}
	return json.Unmarshal(start, &message) == nil && message.Method == "tools/call" && toolcatalog.Public(message.Params.Name)
}

// bearer returns the token of an Authorization header in the Bearer scheme
// (the scheme's name in any case), or "" when it is not one.
func bearer(header string) string {
	scheme, token, ok := strings.Cut(header, " ")
	if !ok || !strings.EqualFold(scheme, "Bearer") {
		return ""
	}
	return strings.TrimSpace(token)
}

// retrySeconds is a wait in whole seconds, rounded up, at least one.
func retrySeconds(d time.Duration) int {
	return max(1, int(math.Ceil(d.Seconds())))
}

type agentTokenKey struct{}

// AgentTokenCarrier is the pipeline's carrier of access tokens: it finds the
// token AgentTokenGate accepted in the request's context, which only a tool
// call made through the agent endpoint has. It reads no header.
type AgentTokenCarrier struct{}

// Read returns the accepted token as a proof.
func (AgentTokenCarrier) Read(r *http.Request) (auth.Proof, bool) {
	token, ok := r.Context().Value(agentTokenKey{}).(string)
	if !ok || token == "" {
		return auth.Proof{}, false
	}
	return auth.Proof{Kind: auth.KindAgentToken, Value: token}, true
}

// Renewed does nothing: a token is never renewed on the client.
func (AgentTokenCarrier) Renewed(http.ResponseWriter, auth.Proof, time.Duration) {}

// Rejected does nothing: the tool call answers not_signed_in.
func (AgentTokenCarrier) Rejected(http.ResponseWriter, auth.Proof) {}
