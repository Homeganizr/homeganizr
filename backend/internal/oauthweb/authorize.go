package oauthweb

import (
	"errors"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"time"

	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/device"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/oauthclient"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The page is one address with three steps: the password, the code of a member
// who has two-step sign-in on, and the answer. The assistant's request stays in
// the address and is checked again at each step. The member's browser is sent back
// to the assistant only once the member approved or refused: until then every
// problem is told on the page, so this address sends nobody anywhere.

// The names of the cookie that ties the steps to one browser, chosen by the
// Secure setting for the same reason as the session cookie's (api.SessionCookie).
// It holds half of the proof of the step before; the other half is in the page.
const (
	CookieName         = "__Host-homeganizr_connect"
	InsecureCookieName = "homeganizr_connect"
)

// The fields of the forms, and their values.
const (
	fieldStep     = "step"
	fieldEmail    = "email"
	fieldPassword = "password"
	fieldProof    = "proof"
	fieldCode     = "code"
	fieldAccess   = "access"
	fieldAnswer   = "answer"

	stepPassword = "password"
	stepCode     = "code"
	stepAnswer   = "answer"

	answerApprove = "approve"
	answerRefuse  = "refuse"
)

// maxState is the longest state an assistant can send.
const maxState = 2048

// challengeShape is a code_challenge of S256: a SHA-256 in unpadded base64url.
var challengeShape = regexp.MustCompile(`^[A-Za-z0-9_-]{43}$`)

// asked reads the assistant's request from the query. problem says what is wrong
// with it, in English, for the person who writes the assistant.
func (s *Server) asked(r *http.Request) (req service.ConnectRequest, problem string) {
	if len(r.URL.RawQuery) > maxQuery {
		return req, "the request is too long"
	}
	q, err := url.ParseQuery(r.URL.RawQuery)
	if err != nil {
		return req, "the query cannot be read"
	}
	if twice(q) {
		return req, "a parameter is there more than once"
	}
	req = service.ConnectRequest{
		ClientID: q.Get("client_id"), ReturnTo: q.Get("redirect_uri"), State: q.Get("state"),
		CodeChallenge: q.Get("code_challenge"), Access: accessFor(q.Get("scope")),
	}
	switch {
	case req.ClientID == "":
		return req, "client_id is missing"
	case req.ReturnTo == "":
		return req, "redirect_uri is missing"
	}
	switch err := s.cfg.Connect.Check(req); {
	case errors.Is(err, service.ErrClientRedirect):
		return req, "redirect_uri is not one the client named"
	case err != nil:
		return req, "client_id is not one of this server, nor the https address of a client's description"
	case q.Get("response_type") != "code":
		return req, "response_type is not code"
	case q.Get("code_challenge_method") != "S256" || !challengeShape.MatchString(req.CodeChallenge):
		return req, "code_challenge is missing or not made with S256"
	case !s.ours(q.Get("resource")):
		return req, "resource is not the agent endpoint of this server"
	case len(req.State) > maxState || strings.ContainsFunc(req.State, func(r rune) bool { return r < ' ' || r > '~' }):
		return req, "state is too long, or holds other characters than visible ASCII"
	}
	return req, ""
}

// accessFor is the access a scope asks for. A name this server does not have is
// passed over. An assistant that asks for nothing it knows asks for both: the
// member decides.
func accessFor(scope string) string {
	names := strings.Fields(scope)
	if slices.Contains(names, scopeRead) && !slices.Contains(names, scopeWrite) {
		return store.AgentAccessRead
	}
	return store.AgentAccessReadWrite
}

func (s *Server) showAuthorize(w http.ResponseWriter, r *http.Request) {
	req, ok := s.begin(w, r)
	if !ok {
		return
	}
	s.render(w, r, http.StatusOK, s.signInPage(r, req))
}

// begin reads the assistant's request, or answers that there is nothing to do
// here.
func (s *Server) begin(w http.ResponseWriter, r *http.Request) (service.ConnectRequest, bool) {
	if s.cfg.PublicDemo {
		s.stop(w, r, http.StatusForbidden, "not_in_public_demo", i18n.ErrorNotInPublicDemo, "")
		return service.ConnectRequest{}, false
	}
	req, problem := s.asked(r)
	if problem != "" {
		s.stop(w, r, http.StatusBadRequest, errInvalidRequest, i18n.ConnectBadRequest, problem)
		return req, false
	}
	return req, true
}

func (s *Server) submitAuthorize(w http.ResponseWriter, r *http.Request) {
	// Another site cannot fill in the page in the member's name.
	if err := s.origin.Check(r); err != nil {
		s.stop(w, r, http.StatusForbidden, "cross_origin", i18n.ConnectOver, "")
		return
	}
	if err := r.ParseForm(); err != nil {
		status := http.StatusBadRequest
		if tooLarge := (*http.MaxBytesError)(nil); errors.As(err, &tooLarge) {
			status = http.StatusRequestEntityTooLarge
		}
		s.stop(w, r, status, "form", i18n.ConnectOver, "")
		return
	}
	req, ok := s.begin(w, r)
	if !ok {
		return
	}
	r = s.withBrowser(r)
	switch r.PostForm.Get(fieldStep) {
	case stepPassword:
		s.takePassword(w, r, req)
	case stepCode:
		s.takeCode(w, r, req)
	case stepAnswer:
		s.takeAnswer(w, r)
	default:
		s.stop(w, r, http.StatusBadRequest, "form", i18n.ConnectOver, "")
	}
}

func (s *Server) takePassword(w http.ResponseWriter, r *http.Request, req service.ConnectRequest) {
	p := s.signInPage(r, req)
	p.Email = r.PostForm.Get(fieldEmail)
	pending, err := s.cfg.Connect.SignIn(r.Context(), req, p.Email, r.PostForm.Get(fieldPassword), clientOf(r))
	if err != nil {
		s.again(w, r, p, err)
		return
	}
	if step := pending.SecondStep; step != nil {
		s.setCookie(w, step.Cookie, service.SecondStepLifetime)
		s.render(w, r, http.StatusOK, s.codePage(r, req, step.Proof))
		return
	}
	s.ask(w, r, pending)
}

func (s *Server) takeCode(w http.ResponseWriter, r *http.Request, req service.ConnectRequest) {
	proof := r.PostForm.Get(fieldProof)
	pending, err := s.cfg.Connect.CompleteSignIn(r.Context(), req, proof, r.PostForm.Get(fieldCode), clientOf(r))
	switch {
	case errors.Is(err, service.ErrSecondStepOver):
		// Back to the password.
		s.again(w, r, s.signInPage(r, req), err)
	case err != nil:
		s.again(w, r, s.codePage(r, req, proof), err)
	default:
		s.ask(w, r, pending)
	}
}

// again shows the step once more with what was wrong, or gives up.
func (s *Server) again(w http.ResponseWriter, r *http.Request, p page, err error) {
	var tooMany *service.TooManyError
	status, code, id := 0, "", i18n.MessageID("")
	switch {
	case errors.Is(err, service.ErrInvalidCredentials):
		status, code, id = http.StatusUnauthorized, "invalid_credentials", i18n.ErrorInvalidCredentials
	case errors.Is(err, service.ErrInvalidEmail):
		status, code, id = http.StatusUnprocessableEntity, "invalid_email", i18n.ErrorInvalidEmailShape
	case errors.Is(err, service.ErrWrongCode):
		status, code, id = http.StatusUnprocessableEntity, "wrong_code", i18n.ErrorWrongCode
	case errors.Is(err, service.ErrSecondStepOver):
		status, code, id = http.StatusUnauthorized, "second_step_over", i18n.ErrorSecondStepOver
	case errors.As(err, &tooMany):
		status, code, id = http.StatusTooManyRequests, "too_many_attempts", i18n.ErrorTooManyAttempts
		if tooMany.Limit == service.LimitTwoStepCodes {
			code, id = "too_many_codes", i18n.ErrorTooManyCodes
		}
		w.Header().Set("Retry-After", seconds(tooMany))
	default:
		s.broken(w, r, err)
		return
	}
	observability.Refused(r.Context(), status, code, "", i18n.Render(i18n.English, id, nil))
	p.Problem = p.text(id)
	s.render(w, r, status, p)
}

// speaking is the request with the member's language in its context, once there
// is one. Before that a page speaks the browser's.
func speaking(r *http.Request, memberLanguage string) *http.Request {
	tag, err := language.Parse(memberLanguage)
	if memberLanguage == "" || err != nil {
		return r
	}
	return r.WithContext(i18n.WithLanguage(r.Context(), tag))
}

// ask shows the member who asks, and for what.
func (s *Server) ask(w http.ResponseWriter, r *http.Request, pending service.PendingApproval) {
	a, err := s.cfg.Connect.Approval(r.Context(), pending.Proof, pending.Cookie)
	r = speaking(r, a.Language)
	switch {
	case errors.Is(err, oauthclient.ErrUnreadable):
		s.stop(w, r, http.StatusBadGateway, "client_unreadable", i18n.ConnectUnreadable, "the client's description could not be read at its address")
		return
	case errors.Is(err, oauthclient.ErrClientAuth):
		s.stop(w, r, http.StatusBadRequest, "client_auth", i18n.ConnectUnusable, "token_endpoint_auth_method is not none")
		return
	case errors.Is(err, service.ErrClientRedirect):
		s.stop(w, r, http.StatusBadRequest, "client_redirect", i18n.ConnectUnusable, "redirect_uri is not one the client's description names")
		return
	case errors.Is(err, oauthclient.ErrDocument), errors.Is(err, oauthclient.ErrUnknownClient), errors.Is(err, service.ErrClientName):
		s.stop(w, r, http.StatusBadRequest, "client_document", i18n.ConnectUnusable, "the client's description does not have the client_id, client_name and redirect_uris it needs")
		return
	case errors.Is(err, service.ErrApprovalOver):
		s.stop(w, r, http.StatusBadRequest, "approval_over", i18n.ConnectOver, "")
		return
	case err != nil:
		s.broken(w, r, err)
		return
	}
	s.setCookie(w, pending.Cookie, service.ApprovalLifetime)
	s.render(w, r, http.StatusOK, s.approvalPage(r, a, pending.Proof))
}

func (s *Server) takeAnswer(w http.ResponseWriter, r *http.Request) {
	proof, cookie := r.PostForm.Get(fieldProof), s.cookie(r)
	var (
		out service.Answered
		err error
	)
	answer := r.PostForm.Get(fieldAnswer)
	switch answer {
	case answerApprove:
		out, err = s.cfg.Connect.Approve(r.Context(), proof, cookie, r.PostForm.Get(fieldAccess))
	case answerRefuse:
		out, err = s.cfg.Connect.Refuse(r.Context(), proof, cookie)
	default:
		err = service.ErrApprovalOver
	}
	r = speaking(r, out.Language)
	switch {
	case errors.Is(err, service.ErrApprovalOver), errors.Is(err, service.ErrInvalidAccess):
		s.stop(w, r, http.StatusBadRequest, "approval_over", i18n.ConnectOver, "")
		return
	case errors.Is(err, service.ErrTooManyConnections):
		s.stop(w, r, http.StatusConflict, "too_many_connections", i18n.ConnectTooMany, "")
		return
	case errors.Is(err, service.ErrTooManyNewConnections):
		s.stop(w, r, http.StatusConflict, "too_many_new_connections", i18n.ConnectTooManyNew, "")
		return
	case err != nil:
		s.broken(w, r, err)
		return
	}
	s.setCookie(w, "", -time.Second)
	back, err := s.back(out)
	if err != nil {
		s.broken(w, r, err)
		return
	}
	// A page that moves on, not a redirect: browsers hold every redirect that
	// follows a form to the page's form-action, and an assistant's address often
	// leads on to another one.
	w.Header().Set("Refresh", "0;url="+back)
	s.render(w, r, http.StatusOK, s.backPage(r, back, answer == answerApprove))
}

// back is the address that carries the member's answer to the assistant, with
// the issuer (RFC 9207).
func (s *Server) back(a service.Answered) (string, error) {
	u, err := url.Parse(a.ReturnTo)
	if err != nil {
		return "", err
	}
	v := url.Values{"iss": {s.cfg.Origin}}
	if a.State != "" {
		v.Set("state", a.State)
	}
	if a.Code != "" {
		v.Set("code", a.Code)
	} else {
		v.Set("error", errAccessDenied)
	}
	if u.RawQuery != "" {
		u.RawQuery += "&"
	}
	u.RawQuery += v.Encode()
	return u.String(), nil
}

// withBrowser is the request with what it says about its browser in its context.
// The half of the second step is in the page's own cookie, not in the app's.
func (s *Server) withBrowser(r *http.Request) *http.Request {
	req := s.cfg.Devices.Request(r)
	req.SecondStep = s.cookie(r)
	return r.WithContext(device.With(r.Context(), req))
}

func (s *Server) cookieName() string {
	if s.cfg.SecureCookies {
		return CookieName
	}
	return InsecureCookieName
}

func (s *Server) cookie(r *http.Request) string {
	c, err := r.Cookie(s.cookieName())
	if err != nil {
		return ""
	}
	return c.Value
}

// setCookie keeps value in the browser for that long; a negative time removes it.
func (s *Server) setCookie(w http.ResponseWriter, value string, keep time.Duration) {
	http.SetCookie(w, &http.Cookie{
		Name: s.cookieName(), Value: value, Path: "/", MaxAge: int(keep.Seconds()),
		HttpOnly: true, Secure: s.cfg.SecureCookies, SameSite: http.SameSiteStrictMode,
	})
}

// stop answers with a page that leads nowhere. detail is for the person who
// writes the assistant.
func (s *Server) stop(w http.ResponseWriter, r *http.Request, status int, rule string, id i18n.MessageID, detail string) {
	observability.Refused(r.Context(), status, rule, "", detail)
	p := s.newPage(r)
	p.Kind, p.Problem, p.Detail = kindStop, p.text(id), detail
	s.render(w, r, status, p)
}

// broken answers a request that failed.
func (s *Server) broken(w http.ResponseWriter, r *http.Request, err error) {
	if r.Context().Err() != nil {
		api.ResponseError(w, r, err)
		return
	}
	logFailure(r.Context(), err)
	p := s.newPage(r)
	p.Kind, p.Problem = kindStop, p.text(i18n.ConnectFailed)
	s.render(w, r, http.StatusInternalServerError, p)
}
