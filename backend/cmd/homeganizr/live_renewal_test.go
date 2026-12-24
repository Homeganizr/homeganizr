package main

import (
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// A window that stays open and connected counts as being used: the timed
// check of the connection renews the session as a request does, so a window
// nobody touches stays signed in. The rules of a request hold for it too:
// the end is pushed back at most once an hour, never past 90 days after the
// session started, and a session that is gone is still found and ended.

// sessionTimes is when the session of member started, was last used and
// ends, as stored.
func (s liveStack) sessionTimes(t *testing.T, member string) (created, used, ends time.Time) {
	t.Helper()
	require.NoError(t, s.superuser.QueryRow(t.Context(),
		"SELECT created_at, last_used_at, expires_at FROM sessions WHERE member_id = $1", member).Scan(&created, &used, &ends))
	return created.UTC(), used.UTC(), ends.UTC()
}

// renewals is how many times the session's end was written through the
// repository since the stack started.
func (s liveStack) renewals() int {
	n := 0
	for _, line := range s.logs.Find("repository call") {
		if line.Str(observability.KeyRepository) == "session" && line.Str(observability.KeyOperation) == "Touch" {
			n++
		}
	}
	return n
}

// checked ticks the live checks twice: the second tick is taken only once the
// check of the first is done.
func (s liveStack) checked(t *testing.T) {
	t.Helper()
	s.liveChecks.Tick(t)
	s.liveChecks.Tick(t)
}

func memberID(t *testing.T, s liveStack, c *http.Cookie) string {
	t.Helper()
	return decodeMe(t, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(c))).Member.Id.String()
}

// A browserWindow is a window of the app left open: it holds the session
// cookie as a browser does (until its Max-Age has run out), keeps one live
// connection, and opens another with the cookie it holds when the server
// closes the one it has, as app/lib/core/live/live_connection.dart does.
type browserWindow struct {
	s       liveStack
	cookie  *http.Cookie
	expires time.Time // when the browser forgets the cookie
	sentAt  time.Time // when the server last sent it
	l       *liveClient
	opened  time.Time
}

func (s liveStack) openWindow(t *testing.T, c *http.Cookie) *browserWindow {
	t.Helper()
	w := &browserWindow{s: s, cookie: c, expires: s.clock.Now().Add(time.Duration(c.MaxAge) * time.Second), sentAt: s.clock.Now()}
	w.connect(t)
	return w
}

// connect opens a connection with the cookie the window holds, which must not
// have run out, and keeps the cookie the handshake sends.
func (w *browserWindow) connect(t *testing.T) {
	t.Helper()
	require.True(t, w.s.clock.Now().Before(w.expires), "the browser still holds the session cookie")
	ws, resp, err := w.s.dial(t, w.cookie)
	require.NoError(t, err)
	require.Equal(t, http.StatusSwitchingProtocols, resp.StatusCode)
	for _, c := range resp.Cookies() {
		if c.Name == w.s.cookieName {
			w.cookie = &http.Cookie{Name: c.Name, Value: c.Value, MaxAge: c.MaxAge}
			w.expires = w.s.clock.Now().Add(time.Duration(c.MaxAge) * time.Second)
			w.sentAt = w.s.clock.Now()
		}
	}
	w.l = newLiveClient(t, ws)
	require.Equal(t, "hello", w.l.next(t).typ)
	w.opened = w.s.clock.Now()
}

// check runs the connection's timed check. A connection open for 24 hours or
// more is closed by it with the close code that asks the browser to
// reconnect, which the window does; a younger one is left open.
func (w *browserWindow) check(t *testing.T) {
	t.Helper()
	w.s.checked(t)
	if w.s.clock.Now().Sub(w.opened) >= 24*time.Hour {
		assert.Equal(t, websocket.StatusServiceRestart, w.l.closedWith(t))
		w.connect(t)
		return
	}
	w.s.stillOpen(t, w.l)
}

// stillOpen fails when the connection has ended, or ends or says anything in
// the next moment. It publishes to every household first: only a connection the
// server still serves is sent the message, so a late close cannot pass unseen.
func (s liveStack) stillOpen(t *testing.T, l *liveClient) {
	t.Helper()
	rows, err := s.superuser.Query(t.Context(), "SELECT id FROM households")
	require.NoError(t, err)
	households, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	require.NoError(t, err)
	for _, id := range households {
		s.hub.Publish(t.Context(), events.ToHousehold(id), events.Message{Type: events.TypePlacesChanged})
	}
	require.Equal(t, "places.changed", l.next(t).typ, "the connection was not expected to end or speak")
	select {
	case e := <-l.events:
		t.Fatalf("the connection was not expected to end or speak: %v %s", e.err, e.msg.raw)
	case <-time.After(60 * time.Millisecond):
	}
}

// A window left open and connected for longer than a session lasts unused is
// still signed in: each check, once the session is due, pushes its end back,
// and the connection is closed now and then so that the browser reconnects
// and is sent the session cookie again, which it keeps for 30 days at most.
func TestLiveCheckKeepsAnIdleConnectedSessionSignedIn(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaID := memberID(t, s, ada)
	w := s.openWindow(t, ada)
	s.liveChecks.Wait(t, 1)
	start := s.clock.Now()
	_, _, firstEnd := s.sessionTimes(t, adaID)

	// 40 days, 12 hours at a time, nobody touching the window.
	for s.clock.Now().Sub(start) < 40*24*time.Hour {
		s.clock.Advance(12 * time.Hour)
		w.check(t)
	}
	require.True(t, s.clock.Now().After(firstEnd), "the first end has passed")
	require.True(t, s.clock.Now().Sub(start) > 30*24*time.Hour+time.Hour)
	_, used, ends := s.sessionTimes(t, adaID)
	assert.Equal(t, s.clock.Now(), used.Add(0), "the last check was a use of the session")
	assert.Equal(t, s.clock.Now().Add(30*24*time.Hour), ends)
	assert.Less(t, s.clock.Now().Sub(w.sentAt), 24*time.Hour+time.Second, "the cookie it holds was sent in the last 24 hours")

	// The cookie the browser holds is a valid sign-in.
	require.True(t, s.clock.Now().Before(w.expires))
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(w.cookie)).Code)
	assert.Equal(t, 1, s.rows(t, "sessions"))
}

// A connection younger than 24 hours is not closed by its checks; the first
// check from 24 hours on closes it, asking the browser to reconnect.
func TestLiveCheckClosesAConnectionOnlyAfter24Hours(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	w := s.openWindow(t, ada)
	s.liveChecks.Wait(t, 1)

	s.clock.Advance(24*time.Hour - time.Second)
	s.checked(t)
	s.stillOpen(t, w.l)
	s.clock.Advance(time.Second)
	s.checked(t)
	assert.Equal(t, websocket.StatusServiceRestart, w.l.closedWith(t))
	require.Eventually(t, func() bool { return len(s.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, "cookie_refresh", s.logs.Find("live connection closed")[0].Str("close_reason"))

	// The next connection is young again.
	w.connect(t)
	s.liveChecks.Wait(t, 1)
	s.clock.Advance(time.Hour)
	s.checked(t)
	s.stillOpen(t, w.l)
}

// The handshake sends the session cookie again, with the life a renewal gives
// it (30 days, or what is left of the 90), though no renewal was due: it was
// renewed a moment ago. A refused handshake sends no cookie.
func TestTheLiveHandshakeSendsTheSessionCookie(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaID := memberID(t, s, ada)
	w := s.openWindow(t, ada)
	s.liveChecks.Wait(t, 1)
	sent := func(resp *http.Response) *http.Cookie {
		for _, c := range resp.Cookies() {
			if c.Name == s.cookieName {
				return c
			}
		}
		return nil
	}

	// Day 75, checked a moment ago: the handshake finds nothing due, and sends
	// the cookie for the 15 days left of the 90.
	for range 3 {
		s.clock.Advance(25 * 24 * time.Hour)
		w.check(t)
	}
	_, usedBefore, _ := s.sessionTimes(t, adaID)
	_, resp, err := s.dial(t, w.cookie)
	require.NoError(t, err)
	c := sent(resp)
	require.NotNil(t, c, "the handshake sends the session cookie")
	assert.Equal(t, w.cookie.Value, c.Value, "the same session")
	assert.Equal(t, 15*24*3600, c.MaxAge, "what is left of the 90 days")
	assert.True(t, c.HttpOnly)
	_, usedAfter, _ := s.sessionTimes(t, adaID)
	assert.Equal(t, usedBefore, usedAfter, "nothing was written")

	// Early on, the life is the 30 days.
	other := s.createHousehold(t, "bea@example.com", "en")
	_, resp, err = s.dial(t, other)
	require.NoError(t, err)
	c = sent(resp)
	require.NotNil(t, c)
	assert.Equal(t, 30*24*3600, c.MaxAge)

	// Refused: from another site, without a session, with one that is unknown.
	for name, headers := range map[string][]string{
		"another site": {"Origin", "https://elsewhere.example"},
		"cross-site":   {"Sec-Fetch-Site", "cross-site"},
	} {
		_, resp, err := s.dial(t, other, headers...)
		require.Error(t, err, name)
		require.NotNil(t, resp, name)
		assert.Empty(t, resp.Cookies(), name)
	}
	bad := s.handshake(t, other, "not a key")
	assert.Equal(t, http.StatusBadRequest, bad.StatusCode)
	assert.Empty(t, bad.Cookies(), "a malformed handshake")
	_, resp, err = s.dial(t, nil)
	require.Error(t, err)
	assert.Empty(t, resp.Cookies(), "no session")
	_, resp, err = s.dial(t, &http.Cookie{Name: s.cookieName, Value: strings.Repeat("A", 43)})
	require.Error(t, err)
	for _, c := range resp.Cookies() {
		assert.Negative(t, c.MaxAge, "an unknown session is only cleared, never given a cookie")
	}
	s.stopHub()
	_, resp, err = s.dial(t, other)
	require.Error(t, err)
	assert.Equal(t, http.StatusServiceUnavailable, resp.StatusCode)
	assert.Empty(t, resp.Cookies(), "the server is shutting down")
}

// Renewing from the check never pushes a session past 90 days after it
// started, and the check ends a session at that day however it was kept.
func TestLiveCheckHoldsTheAbsoluteEnd(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaID := memberID(t, s, ada)
	w := s.openWindow(t, ada)
	s.liveChecks.Wait(t, 1)
	created, _, _ := s.sessionTimes(t, adaID)
	absolute := created.Add(90 * 24 * time.Hour)

	for range 3 { // day 25, 50, 75
		s.clock.Advance(25 * 24 * time.Hour)
		w.check(t)
	}
	s.clock.Advance(14 * 24 * time.Hour) // day 89
	w.check(t)
	_, used, ends := s.sessionTimes(t, adaID)
	assert.Equal(t, s.clock.Now(), used, "renewed on day 89")
	assert.Equal(t, absolute, ends, "30 days from day 89 is past the 90th: the end is the 90th day")
	assert.Equal(t, 24*3600, w.cookie.MaxAge, "and the browser keeps the cookie to that day, no longer")

	s.clock.Advance(2 * 24 * time.Hour) // day 91
	s.checked(t)
	assert.Equal(t, "session.ended", w.l.next(t).typ)
	assert.Equal(t, websocket.StatusNormalClosure, w.l.closedWith(t))
	assert.Equal(t, 0, s.rows(t, "sessions"), "the session was deleted, as a request would")
}

// The check writes as seldom as a request: once an hour at most.
func TestLiveCheckRenewsAtMostOnceAnHour(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaID := memberID(t, s, ada)
	s.open(t, ada)
	s.liveChecks.Wait(t, 1)
	_, start, _ := s.sessionTimes(t, adaID)
	before := s.renewals()

	// Checks within the hour write nothing.
	s.clock.Advance(59 * time.Minute)
	for range 3 {
		s.checked(t)
	}
	_, used, _ := s.sessionTimes(t, adaID)
	assert.Equal(t, start, used)
	assert.Equal(t, before, s.renewals(), "no write within the hour")

	// The first check once the hour is over writes once, however many follow.
	s.clock.Advance(time.Minute)
	for range 3 {
		s.checked(t)
	}
	_, used, _ = s.sessionTimes(t, adaID)
	assert.Equal(t, start.Add(time.Hour), used)
	assert.Equal(t, before+1, s.renewals(), "one write for the three checks")

	// A request in the same hour writes nothing more either.
	s.clock.Advance(10 * time.Minute)
	require.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(ada)).Code)
	s.checked(t)
	assert.Equal(t, before+1, s.renewals())
}

// What ends a session elsewhere still ends the connection at the next check,
// whether or not the session was due for renewal.
func TestLiveCheckStillEndsASessionThatEndedElsewhere(t *testing.T) {
	t.Parallel()
	endings := map[string]func(t *testing.T, s liveStack, household, owner, member string){
		// Sign-out, a new password and a device's removal all end by deleting
		// the session's row, which another instance may do.
		"signed out": func(t *testing.T, s liveStack, _, _, member string) {
			_, err := s.superuser.Exec(t.Context(), "DELETE FROM sessions WHERE member_id = $1", member)
			require.NoError(t, err)
		},
		// The owner-run function the removal calls: it marks the member,
		// retires their credentials and deletes their sessions.
		"member removed": func(t *testing.T, s liveStack, household, owner, member string) {
			tx, err := s.superuser.Begin(t.Context())
			require.NoError(t, err)
			defer func() { _ = tx.Rollback(t.Context()) }()
			_, err = tx.Exec(t.Context(), "SELECT set_config('app.household_id', $1, true)", household)
			require.NoError(t, err)
			var removed bool
			require.NoError(t, tx.QueryRow(t.Context(),
				"SELECT public.remove_member($1::uuid, $2::uuid, $3::uuid, now())", household, member, owner).Scan(&removed))
			require.True(t, removed)
			require.NoError(t, tx.Commit(t.Context()))
		},
	}
	for name, end := range endings {
		for _, due := range []bool{false, true} {
			label := name + ", renewal not due"
			if due {
				label = name + ", renewal due"
			}
			t.Run(label, func(t *testing.T) {
				t.Parallel()
				s := newInviteAppStack(t, liveConfig())
				ls := serveLive(t, s, liveConfig().HTTP)
				ada := ls.createHousehold(t, "ada@example.com", "en")
				owner := membersAPI{s, ada}
				kimCookie, kim := s.inviteMember(t, owner, "Kim", "kim@example.com")
				household := decodeMe(t, ls.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(ada))).Household.Id.String()
				l := ls.open(t, kimCookie)
				ls.liveChecks.Wait(t, 1)
				if due {
					ls.clock.Advance(2 * time.Hour)
				}

				end(t, ls, household, memberID(t, ls, ada), kim.Member.Id.String())
				ls.checked(t)
				assert.Equal(t, "session.ended", l.next(t).typ)
				assert.Equal(t, websocket.StatusNormalClosure, l.closedWith(t))
			})
		}
	}
}

// A request, and opening a connection, are uses of the session as before.
func TestLiveRequestsAndHandshakesRenewTheSession(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaID := memberID(t, s, ada)
	_, start, _ := s.sessionTimes(t, adaID)
	l := s.open(t, ada)

	s.clock.Advance(2 * time.Hour)
	require.Equal(t, http.StatusOK, s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, "Cookie", cookieHeader(ada)).Code)
	assert.Equal(t, "me.updated", l.next(t).typ)
	assert.Equal(t, start.Add(2*time.Hour), s.lastUsed(t, adaID))

	s.clock.Advance(2 * time.Hour)
	s.open(t, ada)
	assert.Equal(t, start.Add(4*time.Hour), s.lastUsed(t, adaID))
}
