package main

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// Tests of the server's first run.

const (
	announceMade       = "this server has no household yet: open the app and enter this setup code"
	announceConfigured = "this server has no household yet: open the app and enter the setup code set in setup.code (HOMEGANIZR_SETUP_CODE)"
)

// adasSetup is a setup that works, with the code given.
func adasSetup(t *testing.T, code string) string {
	t.Helper()
	return setupBody(t, code, "Ada", "ada@example.com", testPassword, "Europe/Paris", "en")
}

// requireNoSetup checks that both setup addresses answer as an address the
// API does not have.
func (s appStack) requireNoSetup(t *testing.T) {
	t.Helper()
	unknown := s.call(t, http.MethodGet, "/api/v1/nothing-here", "")
	require.Equal(t, http.StatusNotFound, unknown.Code)
	for _, rec := range []*httptest.ResponseRecorder{
		s.call(t, http.MethodGet, setupPath, ""),
		s.call(t, http.MethodPost, setupPath, adasSetup(t, testSetupCode)),
		s.call(t, http.MethodPost, setupPath, adasSetup(t, "a wrong code")),
		s.call(t, http.MethodPost, setupPath, setupBody(t, "a wrong code", " ", "no email", "short", "Mars/Olympus", "en")),
	} {
		assert.Equal(t, http.StatusNotFound, rec.Code)
		assert.JSONEq(t, unknown.Body.String(), rec.Body.String())
		assert.Equal(t, unknown.Header().Get("Content-Type"), rec.Header().Get("Content-Type"))
		assert.Empty(t, rec.Header().Values("Set-Cookie"))
	}
}

// restarted is the app of s wired again over the same database, as after a
// restart, with the lines it logs at start.
func (s appStack) restarted(t *testing.T, opts ...stackOption) appStack {
	t.Helper()
	return newAppStack(t, appConfig(testHTTPConfig()), append([]stackOption{func(w *wiring) { w.pool = s.pool }}, opts...)...)
}

// The whole first run with the code the server made: the operator reads it in
// the log, types it, and is the owner, signed in on a device; then there is
// nothing to set up any more, now and after a restart.
func TestTheFirstRunWithTheCodeInTheLog(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Setup.Code = ""
	s := newAppStack(t, cfg)
	line := s.logs.One(announceMade)
	assert.Equal(t, "WARN", line.Level)
	code := line.Str("setup_code")
	assert.Regexp(t, regexp.MustCompile(`^([A-Z2-7]{5}-){4}[A-Z2-7]{5}$`), code)

	rec := s.call(t, http.MethodGet, setupPath, "")
	require.Equal(t, http.StatusNoContent, rec.Code)
	assert.Empty(t, rec.Body.String())

	// A code read on another screen is typed as the person likes: its case,
	// spaces and hyphens do not matter. A stale cookie in the browser does not
	// either.
	code = strings.ToLower(strings.ReplaceAll(code, "-", " "))
	rec = s.call(t, http.MethodPost, setupPath, setupBody(t, "  "+code+"\n", " Ada Lovelace ", " Ada@Example.COM ", testPassword, "Europe/Paris", "fr"),
		"Cookie", s.cookieName+"=stale")
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	me := decodeMe(t, rec)
	assert.Equal(t, "Ada Lovelace", me.Member.Name)
	assert.Equal(t, "ada@example.com", me.Member.Email)
	assert.True(t, me.Member.Owner)
	assert.Equal(t, "fr", string(me.Member.Language))
	assert.Equal(t, "Europe/Paris", me.Household.TimeZone)
	require.NotNil(t, deviceCookie(rec), "the browser is remembered")
	cookie := sessionCookie(rec)
	require.NotNil(t, cookie)
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(cookie)).Code)
	assert.Equal(t, "Maison", placesAPI{s, cookie}.tree(t)[0].Name, "the household has its Home")
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword)).Code)
	s.noMail(t)
	assert.NotContains(t, s.logs.Text(), "ada@example.com")

	s.requireNoSetup(t)
	again := s.restarted(t)
	again.requireNoSetup(t)
	assert.Empty(t, again.logs.Find(announceMade))
	assert.Empty(t, again.logs.Find(announceConfigured))
	assert.Equal(t, 1, s.rows(t, "household"))
}

// Each start makes its own code, and only the running server's works.
func TestARestartMakesANewSetupCode(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Setup.Code = ""
	s := newAppStack(t, cfg)
	again := newAppStack(t, cfg, func(w *wiring) { w.pool = s.pool })
	old, current := s.logs.One(announceMade).Str("setup_code"), again.logs.One(announceMade).Str("setup_code")
	require.NotEqual(t, old, current)
	requireRefusal(t, again.call(t, http.MethodPost, setupPath, adasSetup(t, old)), http.StatusUnprocessableEntity, "wrong_setup_code")
	assert.Equal(t, http.StatusCreated, again.call(t, http.MethodPost, setupPath, adasSetup(t, current)).Code)
}

// The operator's own code is used, spaces around it aside, and the log says
// that the server waits without saying the code.
func TestTheConfiguredSetupCode(t *testing.T) {
	t.Parallel()
	const code = "an operator's code"
	cfg := appConfig(testHTTPConfig())
	cfg.Setup.Code = "  " + code + " "
	s := newAppStack(t, cfg)
	assert.Equal(t, "WARN", s.logs.One(announceConfigured).Level)
	assert.Empty(t, s.logs.Find(announceMade))

	for _, wrong := range []string{"another code", strings.ToUpper(code), strings.ReplaceAll(code, " ", "")} {
		requireRefusal(t, s.call(t, http.MethodPost, setupPath, adasSetup(t, wrong)), http.StatusUnprocessableEntity, "wrong_setup_code")
	}
	require.Equal(t, http.StatusCreated, s.call(t, http.MethodPost, setupPath, adasSetup(t, code)).Code)
	assert.NotContains(t, s.logs.Text(), code)
}

// The code is judged before anything else the person typed, and the password
// is hashed only once it is right.
func TestTheSetupCodeIsCheckedFirst(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	e := requireRefusal(t, s.call(t, http.MethodPost, setupPath,
		setupBody(t, "a wrong code", " ", "no email", "short", "Mars/Olympus", "en"), "Accept-Language", "fr"),
		http.StatusUnprocessableEntity, "wrong_setup_code")
	assert.Equal(t, i18n.Render(i18n.French, i18n.ErrorWrongSetupCode, nil), e.Message)

	// This address has all it may have hashing: a wrong code never gets there.
	for range service.DefaultMaxPerClient {
		release, err := s.passwords.Admit(home)
		require.NoError(t, err)
		defer release()
	}
	requireRefusal(t, s.call(t, http.MethodPost, setupPath, adasSetup(t, "a wrong code"), "X-Forwarded-For", home), http.StatusUnprocessableEntity, "wrong_setup_code")
	requireRefusal(t, s.call(t, http.MethodPost, setupPath, adasSetup(t, testSetupCode), "X-Forwarded-For", home), http.StatusTooManyRequests, "too_many_attempts")
	assert.Zero(t, s.rows(t, "household"))
}

func TestTheFirstRunChecksWhatThePersonTyped(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	body := func(name, email, password, zone string) string {
		return setupBody(t, testSetupCode, name, email, password, zone, "en")
	}
	const email, zone = "bea@example.com", "Europe/Paris"

	for name, tt := range map[string]struct {
		body   string
		status int
		code   string
	}{
		"password of nine characters":             {body("Bea", email, "ééééééééé", zone), http.StatusUnprocessableEntity, "password_too_short"},
		"password too long":                       {body("Bea", email, strings.Repeat("p", 257), zone), http.StatusBadRequest, "invalid_request"},
		"unknown time zone":                       {body("Bea", email, testPassword, "Mars/Olympus"), http.StatusUnprocessableEntity, "invalid_time_zone"},
		"unknown language":                        {setupBody(t, testSetupCode, "Bea", email, testPassword, zone, "de"), http.StatusBadRequest, "invalid_request"},
		"blank name":                              {body("   ", email, testPassword, zone), http.StatusUnprocessableEntity, "invalid_name"},
		"a name of zero-width spaces":             {body("\u200b\u200b", email, testPassword, zone), http.StatusUnprocessableEntity, "invalid_name"},
		"a name of invisible characters":          {body(" \u2060\ufeff\u3164\u2800 ", email, testPassword, zone), http.StatusUnprocessableEntity, "invalid_name"},
		"a name of 81 characters":                 {body(strings.Repeat("n", 81), email, testPassword, zone), http.StatusUnprocessableEntity, "invalid_name"},
		"an email of 255 characters":              {body("Bea", strings.Repeat("a", 243)+"@example.com", testPassword, zone), http.StatusUnprocessableEntity, "invalid_email"},
		"a name of 201 characters":                {body(strings.Repeat("n", 201), email, testPassword, zone), http.StatusBadRequest, "invalid_request"},
		"an email of 601 characters":              {body("Bea", strings.Repeat("a", 589)+"@example.com", testPassword, zone), http.StatusBadRequest, "invalid_request"},
		"not an email":                            {body("Bea", "bea", testPassword, zone), http.StatusUnprocessableEntity, "invalid_email"},
		"a NUL in the name":                       {body("A\x00da", email, testPassword, zone), http.StatusUnprocessableEntity, "invalid_name"},
		"a bell in the name":                      {body("Bea\a", email, testPassword, zone), http.StatusUnprocessableEntity, "invalid_name"},
		"a name that reverses the text after it":  {body("\u202eCarol", email, testPassword, zone), http.StatusUnprocessableEntity, "invalid_name"},
		"a NUL in the email":                      {body("Bea", "b\x00ea@example.com", testPassword, zone), http.StatusUnprocessableEntity, "invalid_email"},
		"an invisible character in the email":     {body("Bea", "bea\u200b@example.com", testPassword, zone), http.StatusUnprocessableEntity, "invalid_email"},
		"a setup code longer than any it can be":  {setupBody(t, strings.Repeat("c", 257), "Bea", email, testPassword, zone, "en"), http.StatusBadRequest, "invalid_request"},
		"no setup code":                           {setupBody(t, "", "Bea", email, testPassword, zone, "en"), http.StatusBadRequest, "invalid_request"},
		"a setup code of nothing but blank space": {setupBody(t, "   ", "Bea", email, testPassword, zone, "en"), http.StatusUnprocessableEntity, "wrong_setup_code"},
	} {
		t.Run(name, func(t *testing.T) {
			rec := s.call(t, http.MethodPost, setupPath, tt.body)
			requireRefusal(t, rec, tt.status, tt.code)
			assert.Nil(t, sessionCookie(rec))
		})
	}
	assert.Empty(t, s.logs.AtLevel("ERROR"), "a refusal is never a server failure")
	assert.Zero(t, s.rows(t, "household"))

	// Ten characters are enough, counted as characters and not bytes.
	assert.Equal(t, http.StatusCreated, s.call(t, http.MethodPost, setupPath, body("Bea", email, "éééééééééé", "America/New_York")).Code)
}

// The limits are on the cleaned value, not on what was sent, and what is
// stored is the trimmed value.
func TestTheFirstRunAcceptsTheLimitsAndStoresTheTrimmedValues(t *testing.T) {
	t.Parallel()
	name80 := strings.Repeat("n", 80)
	email254 := strings.Repeat("a", 242) + "@example.com"
	require.Len(t, email254, 254)
	for label, tt := range map[string]struct{ name, email string }{
		"an email of 254 characters":                       {"Bea", email254},
		"an 80-character name padded to 200 as it is sent": {strings.Repeat(" ", 60) + name80 + strings.Repeat(" ", 60), "padded200@example.com"},
	} {
		t.Run(label, func(t *testing.T) {
			t.Parallel()
			s := newAppStack(t, appConfig(testHTTPConfig()))
			s.setUp(t, tt.name, tt.email, testPassword, "Europe/Paris", "en")
			var name, email string
			require.NoError(t, s.owner.QueryRow(t.Context(),
				`SELECT m.name, c.email FROM members m JOIN credentials c ON c.member_id = m.id`).Scan(&name, &email))
			assert.Equal(t, strings.TrimSpace(tt.name), name)
			assert.Equal(t, tt.email, email)
		})
	}
}

// Wrong codes are limited per network address, as wrong passwords are: past
// the limit even the right code waits, for as long as Retry-After says, and
// only at that address.
func TestWrongSetupCodesAreLimited(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	try := func(addr, code string) *httptest.ResponseRecorder {
		return s.call(t, http.MethodPost, setupPath, adasSetup(t, code), "X-Forwarded-For", addr)
	}
	for i := range service.AddressThreshold {
		requireRefusal(t, try(home, fmt.Sprintf("guess %d", i)), http.StatusUnprocessableEntity, "wrong_setup_code")
	}
	rec := try(home, testSetupCode)
	requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_attempts")
	assert.Equal(t, "60", rec.Header().Get("Retry-After"))
	assert.Zero(t, s.rows(t, "household"))
	requireRefusal(t, try(stranger, "a guess"), http.StatusUnprocessableEntity, "wrong_setup_code")

	s.clock.Advance(time.Minute)
	assert.Equal(t, http.StatusCreated, try(home, testSetupCode).Code)
}

// An attacker with a whole IPv6 /48 gets no more tries than the /48 allows.
func TestWrongSetupCodesAreLimitedPerIPv6Network(t *testing.T) {
	t.Parallel()
	cfg := proxiedConfig()
	cfg.SignIn.NetworkLimit = 6
	s := newAppStack(t, cfg)
	try := func(addr, code string) *httptest.ResponseRecorder {
		return s.call(t, http.MethodPost, setupPath, adasSetup(t, code), "X-Forwarded-For", addr)
	}
	for i := range 6 {
		requireRefusal(t, try(fmt.Sprintf("2001:db8:7:%x::1", i), "a guess"), http.StatusUnprocessableEntity, "wrong_setup_code")
	}
	requireRefusal(t, try("2001:db8:7:ffff::1", testSetupCode), http.StatusTooManyRequests, "too_many_attempts")
	assert.Equal(t, http.StatusCreated, try("2001:db8:8::1", testSetupCode).Code, "another /48")
}

// Wrong codes sent together do not get past the limit.
func TestWrongSetupCodesAtOnceAreLimited(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	codes := make([]int, 2*service.AddressThreshold)
	var wg sync.WaitGroup
	for i := range codes {
		wg.Go(func() { codes[i] = s.call(t, http.MethodPost, setupPath, adasSetup(t, "a guess")).Code })
	}
	wg.Wait()
	compared := 0
	for _, code := range codes {
		if code == http.StatusUnprocessableEntity {
			compared++
			continue
		}
		assert.Equal(t, http.StatusTooManyRequests, code)
	}
	assert.Equal(t, service.AddressThreshold, compared)
}

// Of several setups at once exactly one creates the household; every other
// gets the answer of a server that is set up, and leaves nothing behind.
func TestOneOfSeveralSetupsAtOnceWins(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	recs := make([]*httptest.ResponseRecorder, 6)
	start := make(chan struct{})
	var wg sync.WaitGroup
	for i := range recs {
		body := setupBody(t, testSetupCode, "Ada", fmt.Sprintf("ada%d@example.com", i), testPassword, "Europe/Paris", "en")
		wg.Go(func() {
			<-start
			recs[i] = s.call(t, http.MethodPost, setupPath, body, "X-Forwarded-For", fmt.Sprintf("198.51.100.%d", i+1))
		})
	}
	close(start)
	wg.Wait()
	created := 0
	for _, rec := range recs {
		if rec.Code == http.StatusCreated {
			created++
			continue
		}
		requireRefusal(t, rec, http.StatusNotFound, "not_found")
		assert.Empty(t, rec.Header().Values("Set-Cookie"))
	}
	assert.Equal(t, 1, created)
	for _, table := range []string{"household", "members", "credentials", "places", "sessions", "devices"} {
		assert.Equal(t, 1, s.rows(t, table), table)
	}
	assert.Empty(t, s.logs.AtLevel("ERROR"))
}

func TestTheFirstRunRefusesAnotherOrigin(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	for _, headers := range [][]string{
		{"Sec-Fetch-Site", "cross-site"}, {"Sec-Fetch-Site", "same-site"}, {"Origin", "https://elsewhere.example"},
	} {
		requireRefusal(t, s.call(t, http.MethodPost, setupPath, adasSetup(t, testSetupCode), headers...), http.StatusForbidden, "cross_origin")
	}
	assert.Zero(t, s.rows(t, "household"))
	assert.Equal(t, http.StatusCreated, s.call(t, http.MethodPost, setupPath, adasSetup(t, testSetupCode), "Sec-Fetch-Site", "same-origin").Code)
}

// The code never reaches the log of a request, right or wrong.
func TestTheSetupCodeIsInNoRequestLine(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	s.call(t, http.MethodPost, setupPath, adasSetup(t, "SECRET-GUESS"))
	s.setUp(t, "Ada", "ada@example.com", testPassword, "Europe/Paris", "en")
	assert.NotContains(t, s.logs.Text(), "SECRET-GUESS")
	assert.NotContains(t, s.logs.Text(), testSetupCode)
	assert.NotContains(t, s.logs.Text(), testPassword)
}
