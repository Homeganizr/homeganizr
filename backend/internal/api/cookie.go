package api

import (
	"log/slog"
	"net/http"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// SessionCookieName is the cookie the web app's session travels in.
const SessionCookieName = "homeganizr_session"

// SessionCookie is the session's cookie carrier, for the web app: it reads
// the session from the cookie, and writes the cookie when a session starts,
// is renewed or ends. The cookie is HttpOnly (scripts cannot read it),
// SameSite=Lax (a browser does not send it with a cross-site POST, PATCH or
// DELETE), Path=/, and Secure unless turned off for plain-HTTP development.
//
// Protection against cross-site requests is the cookie's concern, so it
// lives here and not in the authenticator. Three layers:
//   - SameSite=Lax keeps the cookie off cross-site writes;
//   - every body the API takes is JSON (the pipeline refuses anything else),
//     and a cross-origin JSON request needs a CORS preflight the server never
//     grants;
//   - and here, for any method that is not GET, HEAD or OPTIONS, the cookie
//     is ignored unless the browser says the request comes from the app's
//     own origin (Sec-Fetch-Site, or Origin against Host when it is absent:
//     net/http's CrossOriginProtection). That covers what SameSite does not:
//     a sibling subdomain is "same site" but not the same origin.
//
// A request whose cookie is ignored is simply not signed in.
type SessionCookie struct {
	secure bool
	maxAge time.Duration
	origin *http.CrossOriginProtection
}

// NewSessionCookie returns the carrier. secure sets the cookie's Secure
// attribute; maxAge is how long the browser keeps it (the session's
// lifetime, renewed with the session).
func NewSessionCookie(secure bool, maxAge time.Duration) *SessionCookie {
	return &SessionCookie{secure: secure, maxAge: maxAge, origin: http.NewCrossOriginProtection()}
}

var _ Carrier = (*SessionCookie)(nil)

// Read returns the session the cookie carries. On a request that changes
// something and does not come from the app's own origin, the cookie is
// ignored.
func (c *SessionCookie) Read(r *http.Request) (auth.Proof, bool) {
	ck, err := r.Cookie(SessionCookieName)
	if err != nil || ck.Value == "" {
		return auth.Proof{}, false
	}
	if err := c.origin.Check(r); err != nil {
		ctx := r.Context()
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "session cookie ignored on a cross-origin request",
			slog.String(observability.KeyMethod, observability.MethodLabel(r.Method)))
		return auth.Proof{}, false
	}
	return auth.Proof{Kind: auth.KindSession, Value: ck.Value}, true
}

// Renewed sends the cookie again, so the browser keeps it as long as the
// session now lasts.
func (c *SessionCookie) Renewed(w http.ResponseWriter, proof auth.Proof) {
	w.Header().Add("Set-Cookie", c.Issue(proof.Value))
}

// Rejected clears a cookie whose session is unknown or over.
func (c *SessionCookie) Rejected(w http.ResponseWriter, _ auth.Proof) {
	w.Header().Add("Set-Cookie", c.Clear())
}

// Issue is the Set-Cookie value that hands a session to the browser.
func (c *SessionCookie) Issue(token string) string {
	return c.cookie(token, int(c.maxAge/time.Second)).String()
}

// Clear is the Set-Cookie value that makes the browser forget the session.
func (c *SessionCookie) Clear() string {
	return c.cookie("", -1).String()
}

func (c *SessionCookie) cookie(value string, maxAge int) *http.Cookie {
	return &http.Cookie{
		Name:     SessionCookieName,
		Value:    value,
		Path:     "/",
		MaxAge:   maxAge,
		HttpOnly: true,
		Secure:   c.secure,
		SameSite: http.SameSiteLaxMode,
	}
}
