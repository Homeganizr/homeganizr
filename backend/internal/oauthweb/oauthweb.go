// Package oauthweb is this server as an OAuth authorization server for one thing
// only: connecting an assistant to its own agent endpoint (/mcp). It serves what
// an assistant needs to find its way (discovery, registration, tokens) and the
// page on which the member signs in and approves.
//
// It follows the authorization part of the Model Context Protocol, version
// 2026-07-28, and the RFCs that names. The page is plain HTML without a script,
// so that it works in any browser and nothing in it can be made to run. It never
// uses the app's session: the member gives their password each time.
//
// None of this is in the HTTP API's contract: the RFCs are its contract.
package oauthweb

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"math"
	"mime"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/go-chi/chi/v5"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/oauthclient"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The addresses, on the app's own origin.
const (
	ProtectedResourcePath   = "/.well-known/oauth-protected-resource"
	AuthorizationServerPath = "/.well-known/oauth-authorization-server"
	AuthorizePath           = "/oauth/authorize"
	RegisterPath            = "/oauth/register"
	TokenPath               = "/oauth/token" //nolint:gosec // an address, not a secret
	RevokePath              = "/oauth/revoke"

	resourcePath = "/mcp"

	// maxBody is the longest body any of these takes.
	maxBody = 16 << 10
	// maxQuery is the longest query of the page's address.
	maxQuery = 8 << 10
)

// The scopes: what an assistant can ask for. write includes read.
const (
	scopeRead  = "read"
	scopeWrite = "write"
	scopeBoth  = scopeRead + " " + scopeWrite
)

// Connector is what this package needs from the service.
type Connector interface {
	Check(r service.ConnectRequest) error
	SignIn(ctx context.Context, r service.ConnectRequest, email, password string, client service.Client) (service.PendingApproval, error)
	CompleteSignIn(ctx context.Context, r service.ConnectRequest, proof, code string, client service.Client) (service.PendingApproval, error)
	Approval(ctx context.Context, proof, cookie string) (service.ApprovalPage, error)
	Approve(ctx context.Context, proof, cookie, access string) (service.Answered, error)
	Refuse(ctx context.Context, proof, cookie string) (service.Answered, error)
	Exchange(ctx context.Context, in service.CodeExchange, client service.Client) (service.ConnectionTokens, error)
	Refresh(ctx context.Context, clientID, refresh string, client service.Client) (service.ConnectionTokens, error)
	Revoke(ctx context.Context, clientID, token string, client service.Client) error
}

var _ Connector = (*service.ConnectService)(nil)

// Config is what the server is built from.
type Config struct {
	// Origin is the public address of the app: scheme and host, no path. Nothing
	// here is ever taken from a request's Host header.
	Origin  string
	Connect Connector
	// Devices reads what a request says about its browser.
	Devices *api.DeviceCookie
	// SecureCookies is false for development over plain HTTP only.
	SecureCookies bool
	// DocumentationPath is the page that tells an agent how to connect.
	DocumentationPath string
	// PublicDemo refuses every new connection.
	PublicDemo bool
}

// Server serves the addresses.
type Server struct {
	cfg    Config
	origin *http.CrossOriginProtection
}

// New returns the server.
func New(cfg Config) *Server {
	return &Server{cfg: cfg, origin: http.NewCrossOriginProtection()}
}

// Routes adds the addresses to r.
func (s *Server) Routes(r chi.Router) {
	for path, h := range map[string]http.HandlerFunc{
		// The resource is /mcp, so its document is under that name (RFC 9728,
		// section 3.1); clients also look at the root.
		ProtectedResourcePath + resourcePath: s.protectedResource,
		ProtectedResourcePath:                s.protectedResource,
		AuthorizationServerPath:              s.authorizationServer,
		AuthorizePath:                        s.showAuthorize,
	} {
		r.Get(path, h)
		r.Head(path, h)
	}
	limited := r.With(api.MaxBody(maxBody))
	limited.Post(AuthorizePath, s.submitAuthorize)
	limited.Post(RegisterPath, s.register)
	limited.Post(TokenPath, s.token)
	limited.Post(RevokePath, s.revoke)
	r.HandleFunc("/oauth", api.NotFound)
	r.HandleFunc("/oauth/*", api.NotFound)
}

// Challenge is the WWW-Authenticate value that tells an assistant without a
// token that works where to get one. problem is an error code of RFC 6750, or "".
// It is "" on a public demo, which connects nobody.
func (s *Server) Challenge(problem string) string {
	if s.cfg.PublicDemo {
		return ""
	}
	out := `Bearer `
	if problem != "" {
		out += `error="` + problem + `", `
	}
	return out + `resource_metadata="` + s.cfg.Origin + ProtectedResourcePath + resourcePath + `", scope="` + scopeBoth + `"`
}

func (s *Server) resource() string { return s.cfg.Origin + resourcePath }

// ours tells whether resource, when there is one, is this server's agent
// endpoint (RFC 8707): a token made here works nowhere else, and an assistant
// that means another server is told so.
func (s *Server) ours(resource string) bool {
	if resource == "" {
		return true
	}
	got, err := url.Parse(resource)
	if err != nil {
		return false
	}
	want, err := url.Parse(s.resource())
	if err != nil {
		return false
	}
	return strings.EqualFold(got.Scheme, want.Scheme) && strings.EqualFold(got.Host, want.Host) &&
		strings.TrimSuffix(got.EscapedPath(), "/") == want.EscapedPath() &&
		got.RawQuery == "" && got.Fragment == "" && got.User == nil
}

// protectedResource is the document of RFC 9728.
func (s *Server) protectedResource(w http.ResponseWriter, _ *http.Request) {
	writeDocument(w, map[string]any{
		"resource":                 s.resource(),
		"authorization_servers":    []string{s.cfg.Origin},
		"scopes_supported":         []string{scopeRead, scopeWrite},
		"bearer_methods_supported": []string{"header"},
		"resource_name":            "Homeganizr",
		"resource_documentation":   s.cfg.Origin + s.cfg.DocumentationPath,
	})
}

// authorizationServer is the document of RFC 8414.
func (s *Server) authorizationServer(w http.ResponseWriter, _ *http.Request) {
	writeDocument(w, map[string]any{
		"issuer":                                         s.cfg.Origin,
		"authorization_endpoint":                         s.cfg.Origin + AuthorizePath,
		"token_endpoint":                                 s.cfg.Origin + TokenPath,
		"registration_endpoint":                          s.cfg.Origin + RegisterPath,
		"revocation_endpoint":                            s.cfg.Origin + RevokePath,
		"scopes_supported":                               []string{scopeRead, scopeWrite},
		"response_types_supported":                       []string{"code"},
		"response_modes_supported":                       []string{"query"},
		"grant_types_supported":                          []string{grantCode, grantRefresh},
		"token_endpoint_auth_methods_supported":          []string{"none"},
		"revocation_endpoint_auth_methods_supported":     []string{"none"},
		"code_challenge_methods_supported":               []string{"S256"},
		"client_id_metadata_document_supported":          true,
		"authorization_response_iss_parameter_supported": true,
		"ui_locales_supported":                           service.Languages,
		"service_documentation":                          s.cfg.Origin + s.cfg.DocumentationPath,
	})
}

func writeDocument(w http.ResponseWriter, doc map[string]any) {
	h := w.Header()
	h.Set("Content-Type", "application/json")
	h.Set("X-Content-Type-Options", "nosniff")
	// Asked again each time: a new public address shows at once.
	h.Set("Cache-Control", "no-cache")
	// Encoding strings and lists cannot fail; a write error means that the
	// client is gone.
	_ = json.NewEncoder(w).Encode(doc)
}

// The grants of the token endpoint.
const (
	grantCode    = "authorization_code"
	grantRefresh = "refresh_token"
)

// oauthError is an answer in the shape of RFC 6749, section 5.2. The description
// is for the person who writes the assistant, in English; it never repeats what
// was sent.
type oauthError struct {
	status      int
	code        string
	description string
}

func (s *Server) refuse(w http.ResponseWriter, r *http.Request, e oauthError) {
	observability.Refused(r.Context(), e.status, e.code, "", e.description)
	writeSecret(w, e.status, map[string]any{"error": e.code, "error_description": e.description})
}

func writeSecret(w http.ResponseWriter, status int, body map[string]any) {
	h := w.Header()
	h.Set("Content-Type", "application/json")
	h.Set("X-Content-Type-Options", "nosniff")
	h.Set("Cache-Control", "no-store")
	h.Set("Pragma", "no-cache")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(body)
}

func badRequest(code, description string) oauthError {
	return oauthError{status: http.StatusBadRequest, code: code, description: description}
}

// Error codes of the RFCs.
const (
	errInvalidRequest  = "invalid_request"
	errInvalidGrant    = "invalid_grant"
	errInvalidTarget   = "invalid_target"
	errInvalidMetadata = "invalid_client_metadata"
	errInvalidRedirect = "invalid_redirect_uri"
	errAccessDenied    = "access_denied"
	errUnsupported     = "unsupported_grant_type"
	errUnavailable     = "temporarily_unavailable"
)

var errDemo = oauthError{
	status: http.StatusForbidden, code: errAccessDenied,
	description: "This is a public demo that many people share: it connects no assistant.",
}

// register answers an assistant that describes itself (RFC 7591). Nothing is
// stored: the client_id is the description (oauthclient.Register).
func (s *Server) register(w http.ResponseWriter, r *http.Request) {
	if s.cfg.PublicDemo {
		s.refuse(w, r, errDemo)
		return
	}
	if t, _, err := mime.ParseMediaType(r.Header.Get("Content-Type")); err != nil || t != "application/json" {
		s.refuse(w, r, badRequest(errInvalidMetadata, "The body must be JSON (Content-Type: application/json)."))
		return
	}
	var in struct {
		Name      string   `json:"client_name"`
		Redirects []string `json:"redirect_uris"`
		Grants    []string `json:"grant_types"`
	}
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		if s.tooLarge(w, r, err) {
			return
		}
		s.refuse(w, r, badRequest(errInvalidMetadata, "The body is not the JSON object of a client registration."))
		return
	}
	name, ok := service.ClientName(in.Name)
	if !ok {
		s.refuse(w, r, badRequest(errInvalidMetadata, "client_name holds control or invisible characters."))
		return
	}
	// One that cannot be used here is left out, as RFC 7591 allows, and the
	// answer says which are left.
	usable := make([]string, 0, len(in.Redirects))
	for _, u := range in.Redirects {
		if oauthclient.ValidRedirect(u) {
			usable = append(usable, u)
		}
	}
	client, err := oauthclient.Register(name, usable)
	switch {
	case errors.Is(err, oauthclient.ErrNoRedirect):
		s.refuse(w, r, badRequest(errInvalidRedirect, "Name 1 to 10 redirect_uris that are https, or http on localhost, 127.0.0.1 or [::1]."))
		return
	case err != nil:
		s.refuse(w, r, badRequest(errInvalidMetadata, "The client's name and redirect_uris are too long."))
		return
	}
	out := map[string]any{
		"client_id":                  client.ID,
		"redirect_uris":              client.Redirects,
		"token_endpoint_auth_method": "none",
		"grant_types":                []string{grantCode, grantRefresh},
		"response_types":             []string{"code"},
		"scope":                      scopeBoth,
	}
	if name != "" {
		out["client_name"] = name
	}
	writeSecret(w, http.StatusCreated, out)
}

// token gives an assistant its tokens (OAuth 2.1, section 3.2).
func (s *Server) token(w http.ResponseWriter, r *http.Request) {
	form, ok := s.form(w, r)
	if !ok {
		return
	}
	if s.cfg.PublicDemo {
		s.refuse(w, r, errDemo)
		return
	}
	if !s.ours(form.Get("resource")) {
		s.refuse(w, r, badRequest(errInvalidTarget, "resource is not the agent endpoint of this server."))
		return
	}
	id := form.Get("client_id")
	if id == "" {
		s.refuse(w, r, badRequest(errInvalidRequest, "client_id is missing."))
		return
	}
	var (
		out service.ConnectionTokens
		err error
	)
	switch form.Get("grant_type") {
	case grantCode:
		if form.Get("code") == "" || form.Get("code_verifier") == "" {
			s.refuse(w, r, badRequest(errInvalidRequest, "code or code_verifier is missing."))
			return
		}
		out, err = s.cfg.Connect.Exchange(r.Context(), service.CodeExchange{
			ClientID: id, Code: form.Get("code"), Verifier: form.Get("code_verifier"), ReturnTo: form.Get("redirect_uri"),
		}, clientOf(r))
	case grantRefresh:
		if form.Get("refresh_token") == "" {
			s.refuse(w, r, badRequest(errInvalidRequest, "refresh_token is missing."))
			return
		}
		out, err = s.cfg.Connect.Refresh(r.Context(), id, form.Get("refresh_token"), clientOf(r))
	default:
		s.refuse(w, r, badRequest(errUnsupported, "grant_type is neither authorization_code nor refresh_token."))
		return
	}
	switch {
	case errors.Is(err, service.ErrInvalidGrant):
		s.refuse(w, r, badRequest(errInvalidGrant, "The code or the refresh token does not work. Ask the member to connect again."))
		return
	case err != nil:
		s.failed(w, r, err)
		return
	}
	scope := scopeRead
	if out.Granted == store.AgentAccessReadWrite {
		scope = scopeBoth
	}
	writeSecret(w, http.StatusOK, map[string]any{
		"access_token": out.Access, "token_type": "Bearer", "expires_in": int(out.ExpiresIn.Seconds()),
		"refresh_token": out.Refresh, "scope": scope,
	})
}

// revoke ends a connection at the assistant's own wish (RFC 7009). A token that
// belongs to nothing gets the same answer.
func (s *Server) revoke(w http.ResponseWriter, r *http.Request) {
	form, ok := s.form(w, r)
	if !ok {
		return
	}
	if form.Get("token") == "" {
		s.refuse(w, r, badRequest(errInvalidRequest, "token is missing."))
		return
	}
	if err := s.cfg.Connect.Revoke(r.Context(), form.Get("client_id"), form.Get("token"), clientOf(r)); err != nil {
		s.failed(w, r, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusOK)
}

// form reads the body of a request to an endpoint for assistants: a form, each
// parameter once. What the address itself carries is not looked at.
func (s *Server) form(w http.ResponseWriter, r *http.Request) (url.Values, bool) {
	if t, _, err := mime.ParseMediaType(r.Header.Get("Content-Type")); err != nil || t != "application/x-www-form-urlencoded" {
		s.refuse(w, r, badRequest(errInvalidRequest, "The body must be a form (Content-Type: application/x-www-form-urlencoded)."))
		return nil, false
	}
	if err := r.ParseForm(); err != nil {
		if !s.tooLarge(w, r, err) {
			s.refuse(w, r, badRequest(errInvalidRequest, "The body is not a form."))
		}
		return nil, false
	}
	if twice(r.PostForm) {
		s.refuse(w, r, badRequest(errInvalidRequest, "A parameter is there more than once."))
		return nil, false
	}
	return r.PostForm, true
}

func (s *Server) tooLarge(w http.ResponseWriter, r *http.Request, err error) bool {
	var tooLarge *http.MaxBytesError
	if !errors.As(err, &tooLarge) {
		return false
	}
	s.refuse(w, r, oauthError{status: http.StatusRequestEntityTooLarge, code: errInvalidRequest, description: "The body is too large."})
	return true
}

func twice(v url.Values) bool {
	for _, values := range v {
		if len(values) > 1 {
			return true
		}
	}
	return false
}

// failed answers an assistant whose request was not judged.
func (s *Server) failed(w http.ResponseWriter, r *http.Request, err error) {
	if tooMany := (*service.TooManyError)(nil); errors.As(err, &tooMany) {
		w.Header().Set("Retry-After", seconds(tooMany))
		s.refuse(w, r, oauthError{status: http.StatusTooManyRequests, code: errUnavailable, description: "Too many requests that did not work. Wait for the time in Retry-After."})
		return
	}
	api.ResponseError(w, r, err)
}

func seconds(e *service.TooManyError) string {
	return strconv.Itoa(max(1, int(math.Ceil(e.RetryAfter.Seconds()))))
}

// clientOf is the network the request comes from.
func clientOf(r *http.Request) service.Client {
	addr := clientaddr.From(r.Context())
	return service.Client{Address: clientaddr.Key(addr), Network: clientaddr.NetworkKey(addr)}
}

func logFailure(ctx context.Context, err error) {
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "handler failed", observability.Err(err))
}
