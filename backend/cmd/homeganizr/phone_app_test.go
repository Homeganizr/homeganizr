package main

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// phoneAgent is the User-Agent of the Homeganizr app on an iPhone.
const phoneAgent = "Homeganizr/0.1.0 (iPhone)"

// The app on a phone keeps the session and devices cookies itself and sends
// neither Origin nor Sec-Fetch-Site: it signs in, changes something, listens
// and signs out with them like a browser, and is listed under its own name.
func TestThePhoneAppUsesTheSessionCookie(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	s.newMember(t, "ada@example.com")

	phone := newBrowser()
	rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "User-Agent", phoneAgent)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	phone.learn(rec)
	require.NotNil(t, phone.session())
	require.Len(t, phone.markers(t), 1)
	headers := []string{"User-Agent", phoneAgent, "Cookie", phone.header()}

	rec = s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, headers...)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, gen.Fr, decodeMe(t, rec).Member.Language)

	list := s.listDevices(t, phone)
	require.Len(t, list, 2)
	assert.True(t, list[0].Current)
	assert.Equal(t, gen.BrowserFamilyApp, list[0].Browser)
	assert.Equal(t, gen.SystemFamilyIos, list[0].System)

	live := s.open(t, phone.session(), "User-Agent", phoneAgent, "Origin", "")

	rec = s.call(t, http.MethodDelete, "/api/v1/session", "", headers...)
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assertCookieCleared(t, rec)
	assert.Equal(t, "session.ended", live.next(t).typ)
	requireRefusal(t, s.call(t, http.MethodGet, "/api/v1/me", "", headers...), http.StatusUnauthorized, "not_signed_in")
}

// The app's User-Agent opens nothing: a request that names another origin is
// refused as from any browser.
func TestThePhoneAppsNameDoesNotLiftTheOriginCheck(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.newMember(t, "ada@example.com")
	foreign := []string{"User-Agent", phoneAgent, "Origin", "https://evil.example"}
	withCookie := append([]string{"Cookie", ada.header()}, foreign...)

	rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), foreign...)
	requireRefusal(t, rec, http.StatusForbidden, "cross_origin")
	assert.Empty(t, rec.Header().Values("Set-Cookie"))
	requireRefusal(t, s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, withCookie...), http.StatusUnauthorized, "not_signed_in")
	requireRefusal(t, s.call(t, http.MethodDelete, "/api/v1/session", "", withCookie...), http.StatusForbidden, "cross_origin")
	status, e := s.refused(t, ada.session(), foreign...)
	assert.Equal(t, http.StatusForbidden, status)
	assert.Equal(t, "cross_origin", e.Code)

	rec = s.asBrowser(t, ada, http.MethodGet, "/api/v1/me", "")
	require.Equal(t, http.StatusOK, rec.Code, "the session is still on")
	assert.Equal(t, gen.En, decodeMe(t, rec).Member.Language, "and nothing changed")
}
