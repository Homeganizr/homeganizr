package oauthweb

import (
	"bytes"
	"crypto/sha256"
	_ "embed" // the page and its style
	"encoding/base64"
	"html/template"
	"net/http"
	"net/url"
	"strings"

	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/oauthclient"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

var (
	//go:embed page.html
	pageHTML string
	//go:embed page.css
	pageCSS string

	pageTemplate = template.Must(template.New("page").Parse(pageHTML))
	// pagePolicy lets the page load its own style and fonts, send its form here,
	// and nothing else: no script, no frame, no other site.
	pagePolicy = strings.Join([]string{
		"default-src 'none'",
		"style-src 'sha256-" + styleHash() + "'",
		"font-src 'self'",
		"form-action 'self'",
		"frame-ancestors 'none'",
		"base-uri 'none'",
	}, "; ")
)

func styleHash() string {
	sum := sha256.Sum256([]byte(pageCSS))
	return base64.StdEncoding.EncodeToString(sum[:])
}

// The kinds of page.
const (
	kindPassword = "password"
	kindCode     = "code"
	kindAnswer   = "answer"
	kindBack     = "back"
	kindStop     = "stop"
)

// page is what the template shows. Every text in it that comes from outside is a
// plain string, which the template escapes.
type page struct {
	Kind  string
	Lang  string
	Style template.CSS
	tag   language.Tag

	// Action is the page's own address with the assistant's request.
	Action string
	// Assistant is the name it gives itself, or before that is known the host
	// that describes it.
	Assistant string
	// Site is that host; "" when nobody can say who the assistant is.
	Site string
	// BackHost is the host the browser goes back to; "" for this computer.
	BackHost string
	Asked    string

	Email, Proof string
	SignedInAs   string
	AccessOff    bool
	CanWrite     bool

	// BackURL is where the browser goes with the answer.
	BackURL  string
	Approved bool

	Problem string
	Detail  string
}

func (p page) text(id i18n.MessageID) string { return i18n.Render(p.tag, id, nil) }

// T is the text of the page with the short name. The template names only those
// below: another one fails the tests.
func (p page) T(name string) string { return p.text(pageTexts[name]) }

var pageTexts = map[string]i18n.MessageID{
	"title":         i18n.ConnectTitle,
	"assistant":     i18n.ConnectAssistant,
	"from":          i18n.ConnectFrom,
	"unchecked":     i18n.ConnectUnchecked,
	"goesTo":        i18n.ConnectGoesTo,
	"thisComputer":  i18n.ConnectThisComputer,
	"startedBy":     i18n.ConnectStartedByYou,
	"asks":          i18n.ConnectAsks,
	"asksRead":      i18n.ConnectAsksRead,
	"asksWrite":     i18n.ConnectAsksWrite,
	"intro":         i18n.ConnectSignInIntro,
	"email":         i18n.ConnectEmail,
	"password":      i18n.ConnectPassword,
	"continue":      i18n.ConnectContinue,
	"codeIntro":     i18n.ConnectCodeIntro,
	"code":          i18n.ConnectCode,
	"signedInAs":    i18n.ConnectSignedInAs,
	"choose":        i18n.ConnectChoose,
	"readOnly":      i18n.ConnectReadOnly,
	"readOnlyHint":  i18n.ConnectReadOnlyHint,
	"readWrite":     i18n.ConnectReadWrite,
	"readWriteHint": i18n.ConnectReadWriteHint,
	"accessOff":     i18n.ConnectAccessOff,
	"endAnyTime":    i18n.ConnectEndAnyTime,
	"approve":       i18n.ConnectApprove,
	"refuse":        i18n.ConnectRefuse,
	"approved":      i18n.ConnectApproved,
	"refused":       i18n.ConnectRefused,
	"goBack":        i18n.ConnectGoBack,
	"stopped":       i18n.ConnectStopped,
	"detail":        i18n.ConnectDetail,
}

func (s *Server) newPage(r *http.Request) page {
	tag := i18n.Language(r.Context())
	return page{Lang: tag.String(), tag: tag, Style: template.CSS(pageCSS)} //nolint:gosec // our own file
}

// requestPage is a page about the assistant's request.
func (s *Server) requestPage(r *http.Request, req service.ConnectRequest) page {
	p := s.newPage(r)
	p.Action = AuthorizePath + "?" + r.URL.RawQuery
	p.setBack(req.ReturnTo)
	p.Asked = req.Access
	if host, ok := oauthclient.Address(req.ClientID); ok {
		p.Assistant, p.Site = host, host
	} else if c, err := oauthclient.Registered(req.ClientID); err == nil {
		if name, ok := service.ClientName(c.Name); ok && name != "" {
			p.Assistant = name
		} else {
			p.Assistant = hostOf(req.ReturnTo)
		}
	}
	return p
}

func (p *page) setBack(returnTo string) {
	if !oauthclient.OnThisComputer(returnTo) {
		p.BackHost = hostOf(returnTo)
	}
}

// hostOf is the host of an address in lower case: a capital I can look like an l.
func hostOf(address string) string {
	u, err := url.Parse(address)
	if err != nil {
		return ""
	}
	return strings.ToLower(u.Host)
}

func (s *Server) signInPage(r *http.Request, req service.ConnectRequest) page {
	p := s.requestPage(r, req)
	p.Kind = kindPassword
	return p
}

func (s *Server) codePage(r *http.Request, req service.ConnectRequest, proof string) page {
	p := s.requestPage(r, req)
	p.Kind, p.Proof = kindCode, proof
	return p
}

func (s *Server) approvalPage(r *http.Request, a service.ApprovalPage, proof string) page {
	p := s.newPage(r)
	p.Kind, p.Proof, p.Action = kindAnswer, proof, AuthorizePath+"?"+r.URL.RawQuery
	p.Assistant, p.Site, p.Asked = a.ClientName, a.ClientSite, a.Asked
	p.setBack(a.ReturnTo)
	p.SignedInAs = a.MemberName + " (" + a.Email + ")"
	p.AccessOff, p.CanWrite = a.AccessOff, a.Asked == store.AgentAccessReadWrite
	return p
}

func (s *Server) backPage(r *http.Request, back string, approved bool) page {
	p := s.newPage(r)
	p.Kind, p.BackURL, p.Approved = kindBack, back, approved
	return p
}

// Write reports whether the assistant asks to change things.
func (p page) Write() bool { return p.Asked == store.AgentAccessReadWrite }

func (s *Server) render(w http.ResponseWriter, r *http.Request, status int, p page) {
	var out bytes.Buffer
	if err := pageTemplate.Execute(&out, p); err != nil {
		// A fault of the template, which the tests render whole.
		logFailure(r.Context(), err)
		http.Error(w, http.StatusText(http.StatusInternalServerError), http.StatusInternalServerError)
		return
	}
	h := w.Header()
	h.Set("Content-Type", "text/html; charset=utf-8")
	h.Set("Content-Language", p.Lang)
	h.Set("Content-Security-Policy", pagePolicy)
	h.Set("X-Frame-Options", "DENY")
	h.Set("X-Content-Type-Options", "nosniff")
	h.Set("Cross-Origin-Opener-Policy", "same-origin")
	// The address holds the assistant's request: no other site hears it. Not
	// no-referrer, which would hide from this server where its own form comes
	// from.
	h.Set("Referrer-Policy", "same-origin")
	h.Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_, _ = w.Write(out.Bytes())
}
