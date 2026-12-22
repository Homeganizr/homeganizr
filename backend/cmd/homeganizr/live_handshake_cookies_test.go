package main

import (
	"context"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
)

// The live handshake sends the session cookie and the devices cookie again,
// and only with the 101 answer: a handshake refused for any reason, after
// the member was identified or not, sends neither.

// liveFault, when set, wraps what the handler reserves live connections
// with, in the app stacks built after it.
var liveFault func(handler.Live) handler.Live

// withLiveFault sets liveFault for the rest of the test.
func withLiveFault(t *testing.T, wrap func(handler.Live) handler.Live) {
	t.Helper()
	liveFault = wrap
	t.Cleanup(func() { liveFault = nil })
}

// revokingLive ends every reservation it makes before the handler upgrades
// the connection: what a sign-out between the reservation and the upgrade
// does.
type revokingLive struct{ handler.Live }

func (r revokingLive) Reserve(ctx context.Context, id auth.Identity) (*events.Reservation, error) {
	slot, err := r.Live.Reserve(ctx, id)
	if err == nil {
		slot.Release()
	}
	return slot, err
}

// keptCookies lists the session and devices cookies a handshake answer sets,
// those that give the browser a value to keep (a cleared cookie is not one).
func (s liveStack) keptCookies(resp *http.Response) []string {
	var names []string
	for _, c := range resp.Cookies() {
		if c.MaxAge >= 0 && c.Value != "" {
			names = append(names, c.Name)
		}
	}
	return names
}

// devicesCookieName is the name of the devices cookie, which follows the
// session cookie's choice of name.
func (s liveStack) devicesCookieName() string {
	if s.cookieName == api.InsecureSessionCookieName {
		return api.InsecureDevicesCookieName
	}
	return api.DevicesCookieName
}

// signedUpWithDevice signs a member up and returns the Cookie header that
// carries the session and the devices cookie, as a browser sends them.
func (s liveStack) signedUpWithDevice(t *testing.T, email string) (session *http.Cookie, header string) {
	t.Helper()
	rec := s.completeSignup(t, "Ada", email, testPassword, "Europe/Paris", "en")
	session, devices := sessionCookie(rec), deviceCookie(rec)
	require.NotNil(t, session)
	require.NotNil(t, devices, "a sign-in on a new device remembers it")
	return session, cookieHeader(session) + "; " + cookieHeader(devices)
}

func TestARevokedReservationSendsNoCookie(t *testing.T) {
	withLiveFault(t, func(l handler.Live) handler.Live { return revokingLive{l} })
	s := newLiveStack(t, liveConfig())
	session, header := s.signedUpWithDevice(t, "ada@example.com")

	ws, resp, err := s.dial(t, session, "Cookie", header)
	require.Error(t, err)
	require.Nil(t, ws)
	require.NotNil(t, resp)
	assert.Equal(t, http.StatusUnauthorized, resp.StatusCode)
	assert.Empty(t, s.keptCookies(resp), "a handshake refused after the member was identified sends no cookie")
}

func TestTheConnectionLimitSendsNoCookie(t *testing.T) {
	cfg := liveConfig()
	cfg.Live = config.LiveConfig{PingInterval: cfg.Live.PingInterval, SessionCheckInterval: cfg.Live.SessionCheckInterval, MaxConnectionsPerMember: 1, MaxConnections: 10000}
	s := newLiveStack(t, cfg)
	session, header := s.signedUpWithDevice(t, "ada@example.com")
	s.open(t, session, "Cookie", header)

	ws, resp, err := s.dial(t, session, "Cookie", header)
	require.Error(t, err)
	require.Nil(t, ws)
	require.NotNil(t, resp)
	assert.Equal(t, http.StatusTooManyRequests, resp.StatusCode)
	assert.Empty(t, s.keptCookies(resp))
}

func TestAnAcceptedHandshakeSendsTheSessionAndDevicesCookies(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	session, header := s.signedUpWithDevice(t, "ada@example.com")

	_, resp, err := s.dial(t, session, "Cookie", header)
	require.NoError(t, err)
	assert.Equal(t, http.StatusSwitchingProtocols, resp.StatusCode)
	assert.ElementsMatch(t, []string{s.cookieName, s.devicesCookieName()}, s.keptCookies(resp))
	for _, c := range resp.Cookies() {
		assert.Positive(t, c.MaxAge, c.Name)
	}

	// Without the devices cookie, there is none to send again.
	_, resp, err = s.dial(t, session)
	require.NoError(t, err)
	assert.Equal(t, []string{s.cookieName}, s.keptCookies(resp))
}
