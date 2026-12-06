package main

import (
	"context"
	"fmt"
	"net/http"
	"net/netip"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// Wrong tries from one IPv6 /48 count together, whatever the /64 and the
// email: past the network limit the whole /48 is paused, and other networks
// are not.
func TestAnIPv6NetworkIsPausedAsAWhole(t *testing.T) {
	cfg := proxiedConfig()
	cfg.SignIn.NetworkLimit = 6
	s := newAppStack(t, cfg)
	s.createHousehold(t, "ada@example.com", "en")

	for i := range 6 {
		// A new /64 and a new email each time: below every other limit.
		addr := fmt.Sprintf("2001:db8:7:%x::1", i)
		require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, addr, fmt.Sprintf("guess%d@example.com", i), "guess"), "try %d", i+1)
	}
	assert.Equal(t, "network", s.logs.One("sign-in tries paused").Str("limit"))
	rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "X-Forwarded-For", "2001:db8:7:ffff::1")
	assert.Equal(t, http.StatusTooManyRequests, rec.Code, "another /64 of the same /48, even with the right password")
	assert.Equal(t, "too_many_attempts", decodeError(t, rec).Code)
	assert.Equal(t, "60", rec.Header().Get("Retry-After"))
	assert.Equal(t, http.StatusOK, s.signInFrom(t, "2001:db8:8::1", "ada@example.com", testPassword), "another /48")
	assert.Equal(t, http.StatusOK, s.signInFrom(t, "198.51.100.20", "ada@example.com", testPassword), "IPv4 has no such tier")
}

// Once a counter table holds counters.max-rows rows, a sign-in that would
// need a new row is refused with the usual wait answer, without its password
// being checked, the same for an email with an account and one without;
// tries whose rows all exist go on, sessions are untouched, the Warn is
// written once, and the refusals stop once the sweep has removed old rows.
func TestTheCounterCeilingFailsClosed(t *testing.T) {
	cfg := proxiedConfig()
	cfg.Counters.MaxRows = 6
	s := newAppStack(t, cfg)
	// A sweep at start-up, as serve runs it; the next is due an hour later.
	_, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	s.clock.Advance(15 * time.Minute)
	cookie := s.createHousehold(t, "ada@example.com", "en")

	require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, home, "ada@example.com", "guess"))
	require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, stranger, "nobody@example.com", "guess"))
	require.Equal(t, 6, s.rows(t, "sign_in_throttles"), "three rows each: the ceiling is reached")

	known := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "X-Forwarded-For", "203.0.113.50")
	unknown := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "nobody2@example.com", "guess"), "X-Forwarded-For", "203.0.113.51")
	for _, rec := range []int{known.Code, unknown.Code} {
		assert.Equal(t, http.StatusTooManyRequests, rec, "a network without a counter is refused: never unlimited guesses")
	}
	assert.Equal(t, known.Body.String(), unknown.Body.String(), "an email with an account and one without get the same answer")
	assert.Equal(t, known.Header().Get("Retry-After"), unknown.Header().Get("Retry-After"))
	assert.Equal(t, "2700", known.Header().Get("Retry-After"), "the time left until the next sweep, which may make room")
	assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, home, "bea@example.com", "guess"), "a known address with a new email needs new rows too")
	assert.Equal(t, 6, s.rows(t, "sign_in_throttles"), "nothing was added")

	assert.Equal(t, http.StatusOK, s.signInFrom(t, home, "ada@example.com", testPassword), "a try whose counters all exist goes on")
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(cookie)).Code, "a signed-in session is untouched")
	full := s.logs.One("counter table full: requests that need a new row are refused")
	assert.Equal(t, "WARN", full.Level)
	assert.Equal(t, "sign_in_throttles", full.Str("table"))

	s.clock.Advance(2 * time.Hour)
	_, err = s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Equal(t, http.StatusOK, s.signInFrom(t, "203.0.113.50", "ada@example.com", testPassword), "the sweep made room")
	assert.Empty(t, s.logs.AtLevel("ERROR"))
}

// The ceiling holds for the household-creation counters as well.
func TestTheCounterCeilingHoldsForHouseholdCreation(t *testing.T) {
	cfg := proxiedConfig()
	cfg.Counters.MaxRows = 1
	s := newAppStack(t, cfg)
	create := func(addr, email string) *http.Response {
		rec := s.call(t, http.MethodPost, "/api/v1/households", householdBody(t, "Ada", email, testPassword, "Europe/Paris"), "X-Forwarded-For", addr)
		return rec.Result() //nolint:bodyclose // a recorder's body needs no closing
	}
	require.Equal(t, http.StatusCreated, create(home, "a@example.com").StatusCode)
	r := create(stranger, "b@example.com")
	assert.Equal(t, http.StatusTooManyRequests, r.StatusCode, "a new address would need a new counter")
	assert.Equal(t, "3600", r.Header.Get("Retry-After"), "no sweep yet: one sweep interval")
	assert.Equal(t, http.StatusCreated, create(home, "c@example.com").StatusCode, "an address with a counter goes on")
	assert.Equal(t, 1, s.rows(t, "rate_limits"))
}

// The hashing queue is bounded: beyond its waiting places, or beyond what
// one address may have at once, a sign-in is answered at once with the usual
// wait answer (429, Retry-After), never left to time out. The refusals are
// logged at Warn, naming the bound, once a minute with how many there were.
// The test fills the queue itself, so the refusals do not depend on how fast
// passwords are hashed.
func TestAFullHashingQueueAnswersAtOnce(t *testing.T) {
	flood := func(t *testing.T, s appStack, n int, addr func(i int) string) map[int]int {
		t.Helper()
		var (
			mu    sync.Mutex
			codes = map[int]int{}
			wg    sync.WaitGroup
			start = make(chan struct{})
		)
		for i := range n {
			wg.Go(func() {
				<-start
				rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, fmt.Sprintf("n%d@example.com", i), "guess"), "X-Forwarded-For", addr(i))
				mu.Lock()
				codes[rec.Code]++
				mu.Unlock()
				if rec.Code == http.StatusTooManyRequests {
					assert.Equal(t, "too_many_attempts", decodeError(t, rec).Code)
					assert.Equal(t, "1", rec.Header().Get("Retry-After"))
				}
			})
		}
		close(start)
		wg.Wait()
		return codes
	}
	hold := func(t *testing.T, s appStack, client string) func() {
		t.Helper()
		release, err := s.passwords.Admit(client)
		require.NoError(t, err)
		return release
	}

	t.Run("from many addresses", func(t *testing.T) {
		cfg := proxiedConfig()
		cfg.Passwords.MaxConcurrent, cfg.Passwords.MaxWaiting = 1, 1
		s := newAppStack(t, cfg)
		s.createHousehold(t, "ada@example.com", "en")
		// One hashing and one waiting: the queue is full.
		r1, r2 := hold(t, s, "elsewhere"), hold(t, s, "elsewhere")
		codes := flood(t, s, 24, func(i int) string { return fmt.Sprintf("203.0.113.%d", i+1) })
		assert.Equal(t, map[int]int{http.StatusTooManyRequests: 24}, codes)
		refused := s.logs.Find("password hashing refused: queue full")
		require.Len(t, refused, 1, "one line within the minute, however many refusals")
		assert.Equal(t, "WARN", refused[0].Level)
		assert.Equal(t, "hashing_queue", refused[0].Str("limit"))
		assert.InDelta(t, 1, refused[0].Attrs["refused"], 0)

		s.clock.Advance(time.Minute)
		assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, home, "ada@example.com", testPassword))
		refused = s.logs.Find("password hashing refused: queue full")
		require.Len(t, refused, 2, "a minute later, the next line")
		assert.InDelta(t, 24, refused[1].Attrs["refused"], 0, "the 23 held back and this one")
		assert.Empty(t, s.logs.Find("password hashing refused: too many from one address"))

		r1()
		r2()
		assert.Equal(t, http.StatusOK, s.signInFrom(t, home, "ada@example.com", testPassword), "once the flood is over")
	})
	t.Run("from one address", func(t *testing.T) {
		cfg := proxiedConfig()
		cfg.Passwords.MaxPerAddress = 1
		s := newAppStack(t, cfg)
		release := hold(t, s, stranger)
		codes := flood(t, s, 10, func(int) string { return stranger })
		assert.Equal(t, map[int]int{http.StatusTooManyRequests: 10}, codes)
		refused := s.logs.Find("password hashing refused: too many from one address")
		require.Len(t, refused, 1)
		assert.Equal(t, "hashing_per_address", refused[0].Str("limit"))
		assert.Empty(t, s.logs.Find("password hashing refused: queue full"), "the queue was not full")
		assert.Equal(t, http.StatusUnauthorized, s.signInFrom(t, home, "n@example.com", "guess"), "other addresses go on")
		release()
		assert.Equal(t, http.StatusUnauthorized, s.signInFrom(t, stranger, "n@example.com", "guess"))
	})
}

// A try the hashing queue refuses never reaches the password check. It is
// given back to the member's own keys, the email from that address and the
// email from everywhere, so a member retrying during a flood is not paused
// by it; it stays counted on the address and on the IPv6 /48, so a flood
// pauses its own networks.
func TestAQueueRefusalCountsOnTheNetworkOnly(t *testing.T) {
	hold := func(t *testing.T, s appStack, addr string) func() {
		t.Helper()
		release, err := s.passwords.Admit(clientaddr.Key(netip.MustParseAddr(addr)))
		require.NoError(t, err)
		return release
	}
	wrongFrom := func(t *testing.T, s appStack, addr, email string) {
		t.Helper()
		rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, email, "guess"), "X-Forwarded-For", addr)
		require.Equal(t, http.StatusTooManyRequests, rec.Code)
		require.Equal(t, "1", rec.Header().Get("Retry-After"), "refused by the queue, not paused")
	}

	t.Run("given back to the member", func(t *testing.T) {
		cfg := proxiedConfig()
		cfg.Passwords.MaxPerAddress = 1
		cfg.SignIn.EmailLimit = 3
		s := newAppStack(t, cfg)
		s.createHousehold(t, "ada@example.com", "en")
		release := hold(t, s, stranger)
		for range 10 {
			// Twice the pair's threshold, three times the email's.
			wrongFrom(t, s, stranger, "ada@example.com")
		}
		release()
		assert.Equal(t, http.StatusOK, s.signInFrom(t, home, "ada@example.com", testPassword), "the email is not paused")
		assert.Equal(t, http.StatusOK, s.signInFrom(t, stranger, "ada@example.com", testPassword), "nor the email from that address")
	})
	t.Run("kept on the address and the network", func(t *testing.T) {
		cfg := proxiedConfig()
		cfg.Passwords.MaxPerAddress = 1
		cfg.SignIn.NetworkLimit = service.AddressThreshold
		s := newAppStack(t, cfg)
		release := hold(t, s, "2001:db8:9:1::1")
		for i := range service.AddressThreshold {
			wrongFrom(t, s, "2001:db8:9:1::1", fmt.Sprintf("n%d@example.com", i))
		}
		release()
		assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, "2001:db8:9:1::2", "x@example.com", "guess"), "the address (its /64) is paused")
		assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, "2001:db8:9:2::1", "x@example.com", "guess"), "the /48 is paused")
		assert.Equal(t, http.StatusUnauthorized, s.signInFrom(t, "2001:db8:a::1", "x@example.com", "guess"), "another /48 is not")
	})
}

// sign-in.email-window is bounded by how long a counter lives without a
// wrong try: the configuration's bound is the service's ForgetAfter.
func TestTheEmailWindowBoundIsHowLongACounterLives(t *testing.T) {
	assert.Equal(t, service.ForgetAfter, config.MaxEmailWindow)
}

// Households created from one IPv6 /48 count together, whatever the /64,
// past households.creation-network-limit; an address is its /64.
func TestHouseholdCreationIsLimitedPerIPv6Network(t *testing.T) {
	cfg := proxiedConfig()
	cfg.Households.CreationLimit, cfg.Households.CreationNetworkLimit = 2, 3
	s := newAppStack(t, cfg)
	create := func(addr, email string) *http.Response {
		rec := s.call(t, http.MethodPost, "/api/v1/households", householdBody(t, "Ada", email, testPassword, "Europe/Paris"), "X-Forwarded-For", addr)
		return rec.Result() //nolint:bodyclose // a recorder's body needs no closing
	}
	require.Equal(t, http.StatusCreated, create("2001:db8:5::1", "a@example.com").StatusCode)
	require.Equal(t, http.StatusCreated, create("2001:db8:5::2", "b@example.com").StatusCode)
	r := create("2001:db8:5::3", "c@example.com")
	assert.Equal(t, http.StatusTooManyRequests, r.StatusCode, "a third from one /64")
	assert.Equal(t, "3600", r.Header.Get("Retry-After"))
	r = create("2001:db8:5:1::1", "d@example.com")
	assert.Equal(t, http.StatusTooManyRequests, r.StatusCode, "another /64 of the same /48: the fourth from that /48")
	assert.Equal(t, "3600", r.Header.Get("Retry-After"))
	assert.Equal(t, http.StatusCreated, create("2001:db8:6::1", "e@example.com").StatusCode, "another /48")
	assert.Equal(t, http.StatusCreated, create("198.51.100.30", "f@example.com").StatusCode, "IPv4 has no such tier")

	s.clock.Advance(time.Hour)
	assert.Equal(t, http.StatusCreated, create("2001:db8:5:1::1", "d@example.com").StatusCode, "a new window")
}

// A request the client gave up on is not a server failure: no Error, the
// request line records 499, and the failure is detail at Debug.
func TestACancelledRequestIsNotAnError(t *testing.T) {
	s := newAppStack(t, proxiedConfig())
	cookie := s.createHousehold(t, "ada@example.com", "en")
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	rec := s.callContext(t, ctx, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword))
	assert.Equal(t, api.StatusClientClosedRequest, rec.Code)
	rec = s.callContext(t, ctx, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(cookie))
	assert.Equal(t, api.StatusClientClosedRequest, rec.Code, "while identifying the request")

	assert.Empty(t, s.logs.AtLevel("ERROR"))
	gone := s.logs.Find("request cancelled by the client")
	require.Len(t, gone, 2)
	assert.Equal(t, "DEBUG", gone[0].Level)
	var closed []string
	for _, line := range s.logs.Find("request") {
		if status, _ := line.Attrs[observability.KeyStatus].(float64); status == api.StatusClientClosedRequest {
			closed = append(closed, line.Level)
		}
	}
	assert.Equal(t, []string{"INFO", "INFO"}, closed, "each request line records 499, at Info")
	assert.NotContains(t, s.logs.Text(), "ada@example.com", "no content")
}

// serve warns at start-up when the session cookie is not secure.
func TestServeWarnsWhenTheCookieIsNotSecure(t *testing.T) {
	_, appURL := testdb.Migrated(t)
	for _, secure := range []bool{false, true} {
		logger, rec := logtest.New(t)
		ctx, cancel := context.WithCancel(observability.WithLogger(t.Context(), logger))
		cfg := serveConfig(appURL)
		cfg.Session.CookieSecure = secure
		done := make(chan error, 1)
		go func() { done <- serve(ctx, cfg, "t") }()
		require.Eventually(t, func() bool { return len(rec.Find("ready")) == 1 }, 10*time.Second, 10*time.Millisecond)
		cancel()
		require.NoError(t, <-done)
		warn := rec.Find("session cookie is not secure: serve the app over HTTPS and keep session.cookie-secure on outside development")
		if secure {
			assert.Empty(t, warn)
			continue
		}
		require.Len(t, warn, 1)
		assert.Equal(t, "WARN", warn[0].Level)
	}
}

func TestTheCounterCeilingHoldsForHouseholdSignup(t *testing.T) {
	cfg := proxiedConfig()
	cfg.Counters.MaxRows = 2
	s := newAppStack(t, cfg)
	signup := func(addr, email string) *http.Response {
		rec := s.call(t, http.MethodPost, requestConfirmationPath, householdBody(t, "Ada", email, testPassword, "Europe/Paris"), "X-Forwarded-For", addr)
		return rec.Result() //nolint:bodyclose // a recorder's body needs no closing
	}
	const email = "a@example.com"
	require.Equal(t, http.StatusAccepted, signup(home, email).StatusCode)
	confirmationToken(t, s.mailbox.receive(t))
	require.Equal(t, 2, s.rows(t, "rate_limits"), "one address and one recipient counter")
	r := signup(stranger, "b@example.com")
	assert.Equal(t, http.StatusTooManyRequests, r.StatusCode, "a new address would need a new counter")
	assert.Equal(t, "3600", r.Header.Get("Retry-After"), "no sweep yet: one sweep interval")
	r = signup(home, "b@example.com")
	assert.Equal(t, http.StatusTooManyRequests, r.StatusCode, "an existing address still needs a counter for a fresh recipient")
	assert.Equal(t, "3600", r.Header.Get("Retry-After"))
	assert.Equal(t, 1, s.rows(t, "pending_household_confirmations"))
	assert.Equal(t, http.StatusAccepted, signup(home, email).StatusCode, "a real cooldown still gives the inbox answer")
	assert.Equal(t, 1, s.rows(t, "pending_household_confirmations"))
	s.clock.Advance(time.Minute)
	assert.Equal(t, http.StatusAccepted, signup(home, email).StatusCode, "a request with existing counters goes on")
	confirmationToken(t, s.mailbox.receive(t))
	assert.Equal(t, 2, s.rows(t, "rate_limits"))
}

func TestTheSignupAddressCanTakeTheLastCounter(t *testing.T) {
	cfg := proxiedConfig()
	cfg.Counters.MaxRows = 1
	s := newAppStack(t, cfg)
	rec := s.call(t, http.MethodPost, requestConfirmationPath,
		householdBody(t, "Ada", "ada@example.test", testPassword, "UTC"), "X-Forwarded-For", home)
	require.Equal(t, http.StatusTooManyRequests, rec.Code, rec.Body.String())
	assert.Equal(t, "3600", rec.Header().Get("Retry-After"))
	assert.Equal(t, 1, s.rows(t, "rate_limits"))
	assert.Zero(t, s.rows(t, "pending_household_confirmations"))
}

func TestHouseholdSignupIsLimitedPerIPv6Network(t *testing.T) {
	cfg := proxiedConfig()
	cfg.Households.CreationLimit, cfg.Households.CreationNetworkLimit = 2, 3
	s := newAppStack(t, cfg)
	signup := func(addr, email string) *http.Response {
		rec := s.call(t, http.MethodPost, requestConfirmationPath, householdBody(t, "Ada", email, testPassword, "Europe/Paris"), "X-Forwarded-For", addr)
		return rec.Result() //nolint:bodyclose // a recorder's body needs no closing
	}
	require.Equal(t, http.StatusAccepted, signup("2001:db8:5::1", "a@example.com").StatusCode)
	require.Equal(t, http.StatusAccepted, signup("2001:db8:5::2", "b@example.com").StatusCode)
	r := signup("2001:db8:5::3", "c@example.com")
	assert.Equal(t, http.StatusTooManyRequests, r.StatusCode, "a third from one /64")
	assert.Equal(t, "3600", r.Header.Get("Retry-After"))
	rows := s.rows(t, "rate_limits")
	r = signup("2001:db8:5:1::1", "d@example.com")
	assert.Equal(t, http.StatusTooManyRequests, r.StatusCode, "another /64 of the same /48: the fourth from that /48")
	assert.Equal(t, "3600", r.Header.Get("Retry-After"))
	assert.Equal(t, rows, s.rows(t, "rate_limits"), "a refused /48 must not allocate a /64 counter")
	assert.Equal(t, http.StatusAccepted, signup("2001:db8:6::1", "e@example.com").StatusCode, "another /48")
	assert.Equal(t, http.StatusAccepted, signup("198.51.100.30", "f@example.com").StatusCode, "IPv4 has no such tier")

	s.clock.Advance(time.Hour)
	assert.Equal(t, http.StatusAccepted, signup("2001:db8:5:1::1", "d@example.com").StatusCode, "a new window")
}
