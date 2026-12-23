package main

import (
	"fmt"
	"net/http"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// The test requests come from 192.0.2.1 (httptest). Trusting it as a proxy
// lets a test choose each request's address with X-Forwarded-For.
func proxiedConfig() config.Config {
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.TrustedProxies = "192.0.2.1"
	return cfg
}

// signInFrom signs in from the network address addr.
func (s appStack) signInFrom(t *testing.T, addr, email, password string, headers ...string) int {
	t.Helper()
	return s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, email, password), append([]string{"X-Forwarded-For", addr}, headers...)...).Code
}

const (
	home     = "198.51.100.9"
	stranger = "203.0.113.7"
)

// Five wrong tries pause an email from the address they came from, not from
// the member's own connection.
func TestAStrangersWrongTriesDoNotPauseTheMemberAtHome(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	s.createHousehold(t, "ada@example.com", "en")

	for i := range 5 {
		require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, stranger, "ada@example.com", "guess"), "try %d", i+1)
	}
	assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, stranger, "ada@example.com", testPassword), "paused for the stranger, even with the right password")
	assert.Equal(t, http.StatusOK, s.signInFrom(t, home, "ada@example.com", testPassword), "the member signs in at home")
	assert.Equal(t, "email_and_address", s.logs.One("sign-in tries paused").Str("limit"))

	// IPv6 addresses count by their /64: another address of the same
	// network is the same address.
	for range 5 {
		require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, "2001:db8:1:2::1", "ada@example.com", "guess"))
	}
	assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, "2001:db8:1:2:ffff::9", "ada@example.com", testPassword))
	assert.Equal(t, http.StatusOK, s.signInFrom(t, "2001:db8:1:3::1", "ada@example.com", testPassword), "another /64")
}

// Fifty wrong tries in an hour for one email, from any addresses, pause
// that email everywhere: guessing cannot be spread over many addresses.
func TestTheCeilingPerEmailHoldsAcrossAddresses(t *testing.T) {
	t.Parallel()
	cfg := proxiedConfig()
	cfg.SignIn.EmailLimit = 8
	s := newAppStack(t, cfg)
	s.createHousehold(t, "ada@example.com", "en")

	for i := range 8 {
		addr := fmt.Sprintf("203.0.113.%d", 10+i/2) // two tries per address: below both other limits
		require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, addr, "ada@example.com", "guess"), "try %d", i+1)
	}
	rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "X-Forwarded-For", home)
	assert.Equal(t, http.StatusTooManyRequests, rec.Code)
	assert.Equal(t, "60", rec.Header().Get("Retry-After"))
	assert.Equal(t, http.StatusUnauthorized, s.signInFrom(t, home, "bea@example.com", "guess"), "other emails are not paused")

	// The tries spread over more than the window do not add up.
	s.clock.Advance(time.Hour)
	for i := range 7 {
		s.clock.Advance(9 * time.Minute)
		require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, fmt.Sprintf("203.0.113.%d", 30+i), "ada@example.com", "guess"), "try %d", i+1)
	}
	s.clock.Advance(9 * time.Minute) // 63 minutes since the first of these
	assert.Equal(t, http.StatusUnauthorized, s.signInFrom(t, "203.0.113.40", "ada@example.com", "guess"))
	assert.Equal(t, http.StatusOK, s.signInFrom(t, home, "ada@example.com", testPassword))
}

// The first pause is a minute. Once it is over, each further wrong try
// starts the next pause, twice as long, up to fifteen minutes. An hour
// without a wrong try starts the count again.
func TestPausesGrowWithEachWrongTryAfterAPause(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	s.createHousehold(t, "ada@example.com", "en")
	wrong := func() *http.Response {
		rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", "guess"))
		return rec.Result() //nolint:bodyclose // a recorder's body needs no closing
	}

	for range 4 {
		require.Equal(t, http.StatusUnauthorized, wrong().StatusCode)
	}
	require.Equal(t, http.StatusUnauthorized, wrong().StatusCode, "the fifth is checked, and starts the pause")
	var waits []string
	for range 6 {
		r := wrong()
		require.Equal(t, http.StatusTooManyRequests, r.StatusCode)
		waits = append(waits, r.Header.Get("Retry-After"))
		wait, err := strconv.Atoi(r.Header.Get("Retry-After"))
		require.NoError(t, err)
		s.clock.Advance(time.Duration(wait) * time.Second)
		require.Equal(t, http.StatusUnauthorized, wrong().StatusCode, "one wrong try after the pause...")
	}
	assert.Equal(t, []string{"60", "120", "240", "480", "900", "900"}, waits, "...starts the next, doubled, at most 15 minutes")

	s.clock.Advance(time.Hour)
	for range 4 {
		require.Equal(t, http.StatusUnauthorized, wrong().StatusCode)
	}
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword)).Code,
		"after an hour without a wrong try, the count started again")
}

// A refused try writes nothing: once an address is paused, any number of
// tries with new emails adds no row. Counted tries write the same rows
// whether the email has an account or not.
func TestRefusedSignInsWriteNothing(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	s.createHousehold(t, "ada@example.com", "en")

	base := s.rows(t, "sign_in_throttles")
	require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, stranger, "ada@example.com", "guess"))
	known := s.rows(t, "sign_in_throttles") - base
	require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, home, "nobody@example.com", "guess"))
	unknown := s.rows(t, "sign_in_throttles") - base - known
	assert.Equal(t, 3, known, "address, email from that address, email")
	assert.Equal(t, known, unknown, "an email with an account writes what one without does")

	for i := range 19 {
		require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, stranger, fmt.Sprintf("guess%d@example.com", i), "guess"))
	}
	paused := s.rows(t, "sign_in_throttles")
	for i := range 200 {
		require.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, stranger, fmt.Sprintf("flood%d@example.com", i), "guess"))
	}
	assert.Equal(t, paused, s.rows(t, "sign_in_throttles"), "refused tries add no row")
}

// Tries sent at the same moment cannot slip past the limit: each is counted
// before its password is checked, one after the other.
func TestConcurrentWrongTriesHoldTheLimit(t *testing.T) {
	t.Parallel()
	cfg := proxiedConfig()
	// Every try reaches the counting; the hashing queue's bound per address
	// is tested on its own.
	cfg.Passwords.MaxPerAddress = 100
	// The tries wait on each other's counting by design; the request
	// deadline is not what this test checks, and a loaded machine must not
	// turn a slow try into a 504.
	cfg.HTTP.RequestTimeout = time.Minute
	s := newAppStack(t, cfg)
	s.createHousehold(t, "ada@example.com", "en")

	race := func(email func(i int) string, addr string) map[int]int {
		const n = 30
		var (
			mu    sync.Mutex
			codes = map[int]int{}
			wg    sync.WaitGroup
			start = make(chan struct{})
		)
		for i := range n {
			wg.Go(func() {
				<-start
				code := s.signInFrom(t, addr, email(i), "guess")
				mu.Lock()
				codes[code]++
				mu.Unlock()
			})
		}
		close(start)
		wg.Wait()
		return codes
	}

	codes := race(func(int) string { return "ada@example.com" }, stranger)
	assert.Equal(t, map[int]int{http.StatusUnauthorized: 5, http.StatusTooManyRequests: 25}, codes, "one email from one address")

	codes = race(func(i int) string { return fmt.Sprintf("guess%d@example.com", i) }, "203.0.113.99")
	assert.Equal(t, map[int]int{http.StatusUnauthorized: 20, http.StatusTooManyRequests: 10}, codes, "one address, new emails")
	assert.Empty(t, s.logs.AtLevel("ERROR"))
}

// An email holding a control character, NUL included, is refused cleanly,
// counted against the address, and never a server failure.
func TestControlCharactersInASignInAreRefused(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	for i := range 20 {
		rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, fmt.Sprintf("a%d\x00@example.com", i), "x"), "X-Forwarded-For", stranger)
		require.Equal(t, http.StatusUnprocessableEntity, rec.Code, rec.Body.String())
		require.Equal(t, "invalid_email", decodeError(t, rec).Code)
	}
	assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, stranger, "b\x00@example.com", "x"), "counted as wrong tries from the address")
	assert.Equal(t, http.StatusUnprocessableEntity, s.signInFrom(t, home, "c\u202e@example.com", "x"), "an invisible formatting character too")
	assert.Empty(t, s.logs.AtLevel("ERROR"))
	assert.Equal(t, 2, s.rows(t, "sign_in_throttles"), "only the addresses' counters: nothing is kept for such an email")
}

// A sign-in that waits for a hashing slot past the request's deadline gets
// the standard timeout answer, with the deadline's Warn, never a 500 or an
// Error.
//
// Not parallel: a 150 ms request timeout and the production hashing
// parameters are timed against the real clock.
func TestASignInThatTimesOutWaitingToHashIsATimeout(t *testing.T) {
	cfg := appConfig(testHTTPConfig())
	cfg.Passwords.MaxConcurrent = 1
	// Every request comes from one address, and waits: the queue's own
	// bounds are tested on their own (TestAFullHashingQueueAnswersAtOnce).
	cfg.Passwords.MaxPerAddress = 100
	cfg.HTTP.RequestTimeout = 150 * time.Millisecond
	// The production parameters: hashing slow enough that requests queue
	// past the deadline, which is the point here.
	s := newAppStackHashing(t, cfg, service.DefaultPasswordConfig)

	var (
		mu    sync.Mutex
		codes = map[int]int{}
		wg    sync.WaitGroup
	)
	for i := range 16 {
		wg.Go(func() {
			rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, fmt.Sprintf("n%d@example.com", i), "guess"),
				"X-Forwarded-For", fmt.Sprintf("203.0.113.%d", i))
			mu.Lock()
			codes[rec.Code]++
			mu.Unlock()
			if rec.Code == http.StatusGatewayTimeout {
				assert.Equal(t, "timeout", decodeError(t, rec).Code)
			}
		})
	}
	wg.Wait()
	assert.Positive(t, codes[http.StatusGatewayTimeout], "%v", codes)
	assert.Zero(t, codes[http.StatusInternalServerError], "%v", codes)
	assert.Empty(t, s.logs.AtLevel("ERROR"))
	assert.NotEmpty(t, s.logs.Find("request deadline exceeded"))
	for _, line := range s.logs.Find("request deadline exceeded") {
		assert.Equal(t, "WARN", line.Level)
	}
}

// With Secure on, the cookie is __Host-homeganizr_session (Secure, Path=/,
// no Domain), and only that name is read. Plain-HTTP development uses
// homeganizr_session, and reads only that.
func TestTheSessionCookieNameFollowsTheSecureSetting(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	c := s.createHousehold(t, "ada@example.com", "en")
	assert.Equal(t, "__Host-homeganizr_session", c.Name)
	assert.True(t, c.Secure)
	assert.Equal(t, "/", c.Path)
	assert.Empty(t, c.Domain)
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(c)).Code)
	assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", "homeganizr_session="+c.Value).Code,
		"a cookie a sibling subdomain could set is not read")

	cfg := appConfig(testHTTPConfig())
	cfg.Session.CookieSecure = false
	dev := newAppStack(t, cfg)
	d := dev.createHousehold(t, "ada@example.com", "en")
	assert.Equal(t, api.InsecureSessionCookieName, d.Name)
	assert.False(t, d.Secure)
	assert.Equal(t, http.StatusOK, dev.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(d)).Code)
	assert.Equal(t, http.StatusUnauthorized, dev.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", api.SessionCookieName+"="+d.Value).Code)
}

// Signing in, requesting a confirmation email and completing signup must
// all refuse requests from another origin.
func TestCrossSiteSignInAndCreationAreRefused(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	s.createHousehold(t, "ada@example.com", "en")

	for name, headers := range map[string][]string{
		"cross-site":     {"Sec-Fetch-Site", "cross-site"},
		"same-site":      {"Sec-Fetch-Site", "same-site"},
		"foreign origin": {"Origin", "https://evil.example"},
	} {
		t.Run(name, func(t *testing.T) {
			rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), headers...)
			assert.Equal(t, http.StatusForbidden, rec.Code, rec.Body.String())
			assert.Equal(t, "cross_origin", decodeError(t, rec).Code)
			assert.Nil(t, sessionCookie(rec))

			for path, body := range map[string]string{
				requestConfirmationPath: householdBody(t, "Bea", "bea@example.com", testPassword, "Europe/Paris"),
				confirmHouseholdPath:    confirmBody(t, "unused-token", testPassword),
			} {
				rec = s.call(t, http.MethodPost, path, body, headers...)
				assert.Equal(t, http.StatusForbidden, rec.Code, rec.Body.String())
				assert.Equal(t, "cross_origin", decodeError(t, rec).Code)
				assert.Nil(t, sessionCookie(rec))
			}
		})
	}
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "Sec-Fetch-Site", "same-origin").Code)
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword)).Code, "a client that is not a browser")
}

// The sweep deletes expired sessions and the counters that count nothing
// any more, and keeps the rest.
func TestTheSweepDeletesWhatHasExpired(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	// Sessions end by the database's clock: the story is set in the real
	// past, ending two days before now.
	s.clock.Advance(time.Now().Add(-31 * 24 * time.Hour).Sub(s.clock.Now()))
	old := s.createHousehold(t, "ada@example.com", "en")
	require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, stranger, "ada@example.com", "guess"))

	s.clock.Advance(29 * 24 * time.Hour)
	fresh := s.createHousehold(t, "bea@example.com", "en")
	require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, home, "bea@example.com", "guess"))
	s.clock.Advance(2 * 24 * time.Hour)

	r, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Equal(t, int64(1), r.Sessions, "the first household's session ended")
	assert.Equal(t, int64(6), r.Throttles, "both tries' counters are over an hour old")
	assert.Equal(t, int64(6), r.RateLimits, "signup address, confirmation address, both recipients and both tokens")
	assert.Equal(t, 1, s.rows(t, "sessions"))
	assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(old)).Code)
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(fresh)).Code)
}
