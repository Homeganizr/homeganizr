package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha1" //nolint:gosec // what authenticator apps use
	"encoding/base32"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

const (
	twoStepPath      = "/api/v1/me/two-step"
	twoStepSetupPath = twoStepPath + "/setup"
	twoStepOffPath   = twoStepPath + "/removal"
	twoStepCodesPath = twoStepPath + "/recovery-codes"
	secondStepPath   = "/api/v1/session/second-step"
)

// authenticator is a member's authenticator app: it makes the codes from the
// key that the set-up showed, by the clock of the stack.
type authenticator struct {
	s        appStack
	key      string
	recovery []string
}

// at is the code of the time given.
func (a authenticator) at(t *testing.T, when time.Time) string {
	t.Helper()
	secret, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(a.key)
	require.NoError(t, err)
	mac := hmac.New(sha1.New, secret)
	require.NoError(t, binary.Write(mac, binary.BigEndian, when.Unix()/30))
	sum := mac.Sum(nil)
	n := binary.BigEndian.Uint32(sum[sum[19]&0xf:]) & 0x7fffffff
	return fmt.Sprintf("%06d", n%1_000_000)
}

// next waits for the next code, so that it was not used, and returns it.
func (a authenticator) next(t *testing.T) string {
	t.Helper()
	a.s.clock.Advance(30 * time.Second)
	return a.at(t, a.s.clock.Now())
}

// wrong is six digits that no step around now has.
func (a authenticator) wrong(t *testing.T) string {
	t.Helper()
	now := a.s.clock.Now()
	for i := range 100 {
		code, taken := fmt.Sprintf("%06d", i), false
		for step := -3; step <= 3; step++ {
			taken = taken || a.at(t, now.Add(time.Duration(step)*30*time.Second)) == code
		}
		if !taken {
			return code
		}
	}
	t.Fatal("no wrong code")
	return ""
}

func jsonFields(t *testing.T, fields map[string]string) string {
	t.Helper()
	b, err := json.Marshal(fields)
	require.NoError(t, err)
	return string(b)
}

func decoded[T any](t *testing.T, rec *httptest.ResponseRecorder) T {
	t.Helper()
	var out T
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &out), rec.Body.String())
	return out
}

func withPassword(t *testing.T, password string) string {
	t.Helper()
	return jsonFields(t, map[string]string{"password": password})
}

func withPasswordAndCode(t *testing.T, password, code string) string {
	t.Helper()
	return jsonFields(t, map[string]string{"password": password, "code": code})
}

func withCode(t *testing.T, code string) string {
	t.Helper()
	return jsonFields(t, map[string]string{"code": code})
}

func (s appStack) startTwoStep(t *testing.T, b *browser) gen.TwoStepSetup {
	t.Helper()
	rec := s.asBrowser(t, b, http.MethodPost, twoStepSetupPath, withPassword(t, testPassword))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	return decoded[gen.TwoStepSetup](t, rec)
}

// turnOnTwoStep turns it on for the member signed in in b.
func (s appStack) turnOnTwoStep(t *testing.T, b *browser) authenticator {
	t.Helper()
	a := authenticator{s: s, key: s.startTwoStep(t, b).Secret}
	rec := s.asBrowser(t, b, http.MethodPost, twoStepPath, withCode(t, a.next(t)))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	a.recovery = decoded[gen.RecoveryCodes](t, rec).RecoveryCodes
	require.Len(t, a.recovery, 10)
	return a
}

func (s appStack) twoStep(t *testing.T, b *browser) gen.TwoStep {
	t.Helper()
	rec := s.asBrowser(t, b, http.MethodGet, twoStepPath, "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	return decoded[gen.TwoStep](t, rec)
}

// passwordStep gives the right password from addr, and returns the proof.
func (s appStack) passwordStep(t *testing.T, b *browser, addr, email string) string {
	t.Helper()
	rec := s.signInAs(t, b, addr, email, testPassword)
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	require.Nil(t, sessionCookie(rec), "no session before the code")
	require.Nil(t, deviceCookie(rec), "no device is remembered before the code")
	step := decoded[gen.SecondStep](t, rec)
	require.Equal(t, gen.SecondStepNeeded, step.Code)
	return step.Proof
}

func (s appStack) codeStep(t *testing.T, b *browser, addr, proof, code string) *httptest.ResponseRecorder {
	t.Helper()
	rec := s.call(t, http.MethodPost, secondStepPath, jsonFields(t, map[string]string{"proof": proof, "code": code}),
		"X-Forwarded-For", addr, "Cookie", b.header())
	b.learn(rec)
	return rec
}

// withTwoStep is a stack whose owner has two-step sign-in on.
func withTwoStep(t *testing.T, cfg config.Config) (appStack, *browser, authenticator) {
	t.Helper()
	s := newAppStack(t, cfg)
	ada := s.newMember(t, "ada@example.com")
	return s, ada, s.turnOnTwoStep(t, ada)
}

func secondStepCookie(rec *httptest.ResponseRecorder) *http.Cookie {
	for _, c := range rec.Result().Cookies() { //nolint:bodyclose // a recorder's body needs no closing
		if c.Name == api.SecondStepCookieName {
			return c
		}
	}
	return nil
}

func TestTwoStepSignInFromTurningItOnToSigningIn(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	assert.Equal(t, gen.TwoStep{}, s.twoStep(t, ada), "nobody has it on at first")

	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepSetupPath, withPassword(t, "not the password")), http.StatusUnprocessableEntity, "wrong_password")
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepPath, withCode(t, "123456")), http.StatusConflict, "two_step_setup_over")
	first := authenticator{s: s, key: s.startTwoStep(t, ada).Secret}
	setup := s.startTwoStep(t, ada)
	app := authenticator{s: s, key: setup.Secret}
	assert.Contains(t, setup.Uri, "otpauth://totp/Homeganizr:ada%40example.com?secret="+setup.Secret+"&issuer=Homeganizr")
	assert.NotEqual(t, first.key, app.key)

	// A set-up that waits turns nothing on.
	assert.False(t, s.twoStep(t, ada).Enabled)
	assert.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, "ada@example.com", testPassword).Code)
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, app.next(t))), http.StatusConflict, "two_step_off")

	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepPath, withCode(t, first.next(t))), http.StatusUnprocessableEntity, "wrong_code")
	assert.False(t, s.twoStep(t, ada).Enabled)
	confirmed := app.next(t)
	rec := s.asBrowser(t, ada, http.MethodPost, twoStepPath, withCode(t, confirmed))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	codes := decoded[gen.RecoveryCodes](t, rec).RecoveryCodes
	assert.Len(t, codes, 10)
	state := s.twoStep(t, ada)
	assert.True(t, state.Enabled)
	assert.Equal(t, 10, *state.RecoveryCodesLeft)
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepSetupPath, withPassword(t, testPassword)), http.StatusConflict, "two_step_on")
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepPath, withCode(t, app.next(t))), http.StatusConflict, "two_step_on")

	// The password alone opens nothing.
	b := newBrowser()
	rec = s.signInAs(t, b, home, "ada@example.com", testPassword)
	require.Equal(t, http.StatusAccepted, rec.Code)
	assert.Nil(t, sessionCookie(rec))
	c := secondStepCookie(rec)
	require.NotNil(t, c)
	assert.True(t, c.HttpOnly && c.Secure)
	assert.Equal(t, http.SameSiteStrictMode, c.SameSite)
	assert.Equal(t, "/", c.Path)
	assert.Equal(t, 300, c.MaxAge)
	step := decoded[gen.SecondStep](t, rec)
	assert.Equal(t, s.clock.Now().Add(5*time.Minute), step.ExpiresAt.UTC())
	assert.NotContains(t, rec.Body.String(), c.Value, "the browser's half is in the cookie alone")
	assert.Equal(t, http.StatusUnauthorized, s.asBrowser(t, b, http.MethodGet, "/api/v1/me", "").Code)

	requireRefusal(t, s.codeStep(t, b, home, step.Proof, confirmed), http.StatusUnprocessableEntity, "wrong_code")
	code := app.next(t)
	rec = s.codeStep(t, b, home, step.Proof, code)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, "ada@example.com", decodeMe(t, rec).Member.Email)
	require.NotNil(t, deviceCookie(rec))
	assert.Equal(t, http.StatusOK, s.asBrowser(t, b, http.MethodGet, "/api/v1/me", "").Code)

	// Neither the proof nor the code works again.
	requireRefusal(t, s.codeStep(t, b, home, step.Proof, app.next(t)), http.StatusGone, "second_step_over")
	again := newBrowser()
	requireRefusal(t, s.codeStep(t, again, home, s.passwordStep(t, again, home, "ada@example.com"), code), http.StatusUnprocessableEntity, "wrong_code")

	// A remembered device is asked for the code too, and stays one device.
	devices := len(s.listDevices(t, b))
	require.Equal(t, http.StatusOK, s.codeStep(t, b, home, s.passwordStep(t, b.devicesOnlyInPlace(), home, "ada@example.com"), app.next(t)).Code)
	assert.Len(t, s.listDevices(t, b), devices)
}

// devicesOnlyInPlace drops all but the devices cookie, as signing out does.
func (b *browser) devicesOnlyInPlace() *browser {
	b.cookies = b.devicesOnly().cookies
	return b
}

func TestASetupRunsOut(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	app := authenticator{s: s, key: s.startTwoStep(t, ada).Secret}
	s.clock.Advance(service.TwoStepSetupLifetime)
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepPath, withCode(t, app.next(t))), http.StatusConflict, "two_step_setup_over")
	r, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Equal(t, int64(1), r.TwoStep)
	assert.Zero(t, s.rows(t, "two_step"))
}

func TestARecoveryCodeWorksOnce(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	version := decodeMe(t, s.asBrowser(t, ada, http.MethodGet, "/api/v1/me", "")).Version
	b := newBrowser()
	typed := " " + strings.ToLower(strings.ReplaceAll(app.recovery[3], "-", " "))
	require.Equal(t, http.StatusOK, s.codeStep(t, b, home, s.passwordStep(t, b, home, "ada@example.com"), typed).Code)
	assert.Equal(t, 9, *s.twoStep(t, ada).RecoveryCodesLeft)
	assert.Greater(t, decodeMe(t, s.asBrowser(t, ada, http.MethodGet, "/api/v1/me", "")).Version, version)
	assert.Equal(t, 1, len(s.logs.Find("recovery code used")))
	other := newBrowser()
	requireRefusal(t, s.codeStep(t, other, home, s.passwordStep(t, other, home, "ada@example.com"), app.recovery[3]), http.StatusUnprocessableEntity, "wrong_code")

	// Another member's recovery code is none of mine.
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	hers := s.turnOnTwoStep(t, kim)
	requireRefusal(t, s.codeStep(t, other, home, s.passwordStep(t, other, home, "ada@example.com"), hers.recovery[0]), http.StatusUnprocessableEntity, "wrong_code")
	assert.Equal(t, 10, *s.twoStep(t, kim).RecoveryCodesLeft)
}

// Of requests sent together with one code, or with one proof, a single one gets
// a session.
func TestACodeOpensOneSessionWhenRequestsRace(t *testing.T) {
	t.Parallel()
	const racers = 6
	race := func(t *testing.T, s appStack, app authenticator, code func() string, oneProof bool) {
		t.Helper()
		browsers, proofs := make([]*browser, racers), make([]string, racers)
		for i := range racers {
			if oneProof && i > 0 {
				browsers[i], proofs[i] = browsers[0].copyOf(), proofs[0]
				continue
			}
			browsers[i] = newBrowser()
			proofs[i] = s.passwordStep(t, browsers[i], fmt.Sprintf("198.51.100.%d", i+1), "ada@example.com")
		}
		before, given := s.rows(t, "sessions"), code()
		statuses := make([]int, racers)
		release := s.holdMemberRow(t, "ada@example.com")
		var wg sync.WaitGroup
		for i := range racers {
			wg.Go(func() {
				statuses[i] = s.codeStep(t, browsers[i], fmt.Sprintf("198.51.100.%d", i+1), proofs[i], given).Code
			})
		}
		s.waitForALockWait(t, 2)
		release()
		wg.Wait()
		opened := 0
		for _, status := range statuses {
			if status == http.StatusOK {
				opened++
				continue
			}
			assert.Contains(t, []int{http.StatusUnprocessableEntity, http.StatusGone}, status)
		}
		assert.Equal(t, 1, opened, "%v", statuses)
		assert.Equal(t, before+1, s.rows(t, "sessions"))
	}
	for _, oneProof := range []bool{false, true} {
		t.Run(fmt.Sprintf("a code of the app, one proof %t", oneProof), func(t *testing.T) {
			t.Parallel()
			s, _, app := withTwoStep(t, proxiedConfig())
			race(t, s, app, func() string { return app.next(t) }, oneProof)
		})
		t.Run(fmt.Sprintf("a recovery code, one proof %t", oneProof), func(t *testing.T) {
			t.Parallel()
			s, ada, app := withTwoStep(t, proxiedConfig())
			race(t, s, app, func() string { return app.recovery[0] }, oneProof)
			assert.Equal(t, 9, *s.twoStep(t, ada).RecoveryCodesLeft)
		})
	}
}

func TestFiveWrongCodesEndTheProof(t *testing.T) {
	t.Parallel()
	s, _, app := withTwoStep(t, proxiedConfig())
	b := newBrowser()
	proof := s.passwordStep(t, b, home, "ada@example.com")
	for range 4 {
		requireRefusal(t, s.codeStep(t, b, home, proof, app.wrong(t)), http.StatusUnprocessableEntity, "wrong_code")
	}
	requireRefusal(t, s.codeStep(t, b, home, proof, app.wrong(t)), http.StatusGone, "second_step_over")
	assert.Zero(t, s.rows(t, "second_steps"))
	// Past the pause the five started, the right code finds no proof.
	s.clock.Advance(service.FirstPause)
	requireRefusal(t, s.codeStep(t, b, home, proof, app.next(t)), http.StatusGone, "second_step_over")
}

// Codes sent together, each from an address of its own so that no pause of an
// address stops them, are still five at most for one proof.
func TestWrongCodesSentTogetherEndTheProof(t *testing.T) {
	t.Parallel()
	s, _, app := withTwoStep(t, proxiedConfig())
	b := newBrowser()
	proof := s.passwordStep(t, b, home, "ada@example.com")
	wrong := app.wrong(t)
	statuses := make([]int, 12)
	var wg sync.WaitGroup
	for i := range statuses {
		wg.Go(func() { statuses[i] = s.codeStep(t, b.copyOf(), fmt.Sprintf("198.51.100.%d", i+1), proof, wrong).Code })
	}
	wg.Wait()
	judged := 0
	for _, status := range statuses {
		if status == http.StatusUnprocessableEntity {
			judged++
		} else {
			assert.Equal(t, http.StatusGone, status)
		}
	}
	assert.Equal(t, 4, judged, "the fifth one ends it")
	requireRefusal(t, s.codeStep(t, b, "198.51.100.200", proof, app.next(t)), http.StatusGone, "second_step_over")
}

// Whoever knows the password cannot guess codes without end: a right password
// does not start the count of wrong codes again, wherever it is given.
func TestARightPasswordBuysNoMoreGuesses(t *testing.T) {
	t.Parallel()
	guess := func(t *testing.T, s appStack, app authenticator, b *browser, addr string, between func()) (judged int) {
		t.Helper()
		for range 12 {
			rec := s.signInAs(t, b, addr, "ada@example.com", testPassword)
			if rec.Code == http.StatusTooManyRequests {
				requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_attempts")
				return judged
			}
			require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
			rec = s.codeStep(t, b, addr, decoded[gen.SecondStep](t, rec).Proof, app.wrong(t))
			requireRefusal(t, rec, http.StatusUnprocessableEntity, "wrong_code")
			judged++
			between()
		}
		return judged
	}
	t.Run("from one address", func(t *testing.T) {
		t.Parallel()
		s, _, app := withTwoStep(t, proxiedConfig())
		assert.Equal(t, service.PairThreshold, guess(t, s, app, newBrowser(), stranger, func() {}))
		// Another address goes on: the member at home is not paused.
		b := newBrowser()
		assert.Equal(t, http.StatusOK, s.codeStep(t, b, home, s.passwordStep(t, b, home, "ada@example.com"), app.next(t)).Code)
		// After the pause, one more wrong code starts the next one.
		s.clock.Advance(service.FirstPause)
		assert.Equal(t, 1, guess(t, s, app, newBrowser(), stranger, func() {}))
	})
	t.Run("from many addresses", func(t *testing.T) {
		t.Parallel()
		cfg := proxiedConfig()
		cfg.SignIn.EmailLimit = 8
		s, _, app := withTwoStep(t, cfg)
		judged := 0
		for i := range 20 {
			b, addr := newBrowser(), fmt.Sprintf("203.0.113.%d", i+1)
			rec := s.signInAs(t, b, addr, "ada@example.com", testPassword)
			if rec.Code == http.StatusTooManyRequests {
				break
			}
			require.Equal(t, http.StatusUnprocessableEntity, s.codeStep(t, b, addr, decoded[gen.SecondStep](t, rec).Proof, app.wrong(t)).Code)
			judged++
		}
		assert.Equal(t, 8, judged)
	})
	t.Run("from a remembered device, asking for the password again in between", func(t *testing.T) {
		t.Parallel()
		s, ada, app := withTwoStep(t, proxiedConfig())
		thief := ada.devicesOnly()
		assert.Equal(t, service.PairThreshold, guess(t, s, app, thief, home, func() {
			rec := s.asBrowser(t, ada, http.MethodPost, "/api/v1/me/email-change", jsonFields(t, map[string]string{"password": testPassword, "email": "new@example.com"}))
			assert.Contains(t, []int{http.StatusAccepted, http.StatusTooManyRequests}, rec.Code, rec.Body.String())
		}))
		// A stranger's count is another: the member signs in elsewhere.
		b := newBrowser()
		assert.Equal(t, http.StatusOK, s.codeStep(t, b, home, s.passwordStep(t, b, home, "ada@example.com"), app.next(t)).Code)
	})
	t.Run("signed in, with the forms of Me", func(t *testing.T) {
		t.Parallel()
		s, ada, app := withTwoStep(t, proxiedConfig())
		for i := range service.PairThreshold {
			requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, app.wrong(t))), http.StatusUnprocessableEntity, "wrong_code")
			if i < service.PairThreshold-1 {
				require.Equal(t, http.StatusCreated, s.createToken(t, ada, testPassword).Code)
			}
		}
		requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepCodesPath, withPasswordAndCode(t, testPassword, app.next(t))), http.StatusTooManyRequests, "too_many_attempts")
		s.clock.Advance(service.FirstPause)
		require.Equal(t, http.StatusOK, s.asBrowser(t, ada, http.MethodPost, twoStepCodesPath, withPasswordAndCode(t, testPassword, app.next(t))).Code)
		assert.Zero(t, s.failuresOfTheMarkedDevice(t), "both right: the count starts again")
	})
	t.Run("a new password keeps the count of the device", func(t *testing.T) {
		t.Parallel()
		s, ada, app := withTwoStep(t, proxiedConfig())
		for range 3 {
			requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, app.wrong(t))), http.StatusUnprocessableEntity, "wrong_code")
		}
		rec := s.asBrowser(t, ada, http.MethodPut, "/api/v1/me/password", jsonFields(t, map[string]string{"password": testPassword, "new_password": newPassword}))
		require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
		assert.Equal(t, 3, s.failuresOfTheMarkedDevice(t))
	})
}

// A sign-in that fails after the password was found right, which an impatient
// client can bring about, does not start the count of wrong codes again either.
func TestAFailedSignInBuysNoMoreGuesses(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	for range 3 {
		requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, app.wrong(t))), http.StatusUnprocessableEntity, "wrong_code")
	}
	_, err := s.owner.Exec(t.Context(), `ALTER TABLE second_steps ADD CONSTRAINT broken CHECK (false)`)
	require.NoError(t, err)
	require.Equal(t, http.StatusInternalServerError, s.signInAs(t, ada.devicesOnly(), home, "ada@example.com", testPassword).Code)
	assert.Equal(t, 3, s.failuresOfTheMarkedDevice(t))
}

// The proof is good for the second step alone, and only in the browser that gave
// the password.
func TestTheProofIsForOneStepInOneBrowser(t *testing.T) {
	t.Parallel()
	s, _, app := withTwoStep(t, proxiedConfig())
	ada, thief := newBrowser(), newBrowser()
	proof := s.passwordStep(t, ada, home, "ada@example.com")

	requireRefusal(t, s.codeStep(t, thief, stranger, proof, app.next(t)), http.StatusGone, "second_step_over")
	s.passwordStep(t, thief, stranger, "ada@example.com") // a cookie of their own
	requireRefusal(t, s.codeStep(t, thief, stranger, proof, app.next(t)), http.StatusGone, "second_step_over")

	for _, value := range []string{proof, ada.cookies[api.SecondStepCookieName].Value} {
		rec := s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", api.SessionCookieName+"="+value)
		requireRefusal(t, rec, http.StatusUnauthorized, "not_signed_in")
		requireRefusal(t, s.resetPassword(t, value, newPassword), http.StatusGone, "password_reset_link_unusable")
		requireRefusal(t, s.call(t, http.MethodPost, acceptInvitePath, linkBody(t, value, newPassword)), http.StatusGone, "invite_link_unusable")
		requireRefusal(t, s.call(t, http.MethodPost, "/api/v1/email-confirmations", linkBody(t, value, testPassword)), http.StatusGone, "email_change_link_unusable")
		assert.Equal(t, http.StatusUnauthorized, s.rawMCP(t, "Authorization", "Bearer "+value).Code)
	}
	// None of it was a try at the member's own.
	assert.Equal(t, http.StatusOK, s.codeStep(t, ada, home, proof, app.next(t)).Code)

	late := newBrowser()
	proof = s.passwordStep(t, late, home, "ada@example.com")
	s.clock.Advance(service.SecondStepLifetime)
	requireRefusal(t, s.codeStep(t, late, home, proof, app.at(t, s.clock.Now())), http.StatusGone, "second_step_over")
	r, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Positive(t, r.TwoStep)
	assert.Zero(t, s.rows(t, "second_steps"))
}

func TestTheSecondStepIsSameOrigin(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	b := newBrowser()
	proof := s.passwordStep(t, b, home, "ada@example.com")
	rec := s.call(t, http.MethodPost, secondStepPath, jsonFields(t, map[string]string{"proof": proof, "code": app.next(t)}),
		"Cookie", b.header(), "Sec-Fetch-Site", "cross-site")
	requireRefusal(t, rec, http.StatusForbidden, "cross_origin")
	for _, path := range []string{twoStepPath, twoStepSetupPath, twoStepOffPath, twoStepCodesPath, "/api/v1/members/" + uuid.NewString() + "/two-step-removal"} {
		rec := s.call(t, http.MethodPost, path, `{}`, "Cookie", ada.header(), "Sec-Fetch-Site", "same-site")
		requireRefusal(t, rec, http.StatusForbidden, "cross_origin")
	}
}

// Without the password, nothing tells a member who has it on from one who has
// not, or from nobody.
func TestTheRefusedPasswordStepTellsNothing(t *testing.T) {
	t.Parallel()
	s, ada, _ := withTwoStep(t, proxiedConfig())
	s.invitedMember(t, ada, "Kim", "kim@example.com")
	var answers []string
	for i, email := range []string{"ada@example.com", "kim@example.com", "nobody@example.com"} {
		addr := fmt.Sprintf("203.0.113.%d", i+1)
		for range 5 {
			rec := s.signInAs(t, newBrowser(), addr, email, "guess")
			requireRefusal(t, rec, http.StatusUnauthorized, "invalid_credentials")
			assert.Empty(t, rec.Header().Values("Set-Cookie"))
			answers = append(answers, rec.Body.String())
		}
		requireRefusal(t, s.signInAs(t, newBrowser(), addr, email, testPassword), http.StatusTooManyRequests, "too_many_attempts")
	}
	for _, a := range answers {
		assert.Equal(t, answers[0], a)
	}
}

// A reset link sets the password and leads to the second step: whoever reads the
// member's mail does not get in, and two-step sign-in stays on.
func TestAResetLinkLeadsToTheCode(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	old := newBrowser()
	oldProof := s.passwordStep(t, old, home, "ada@example.com")
	s.askedReset(t, "ada@example.com")
	link := resetToken(t, s.mailbox.receive(t))

	b := newBrowser()
	rec := s.resetPassword(t, link, newPassword)
	b.learn(rec)
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	assert.Nil(t, sessionCookie(rec))
	assert.Nil(t, deviceCookie(rec))
	assert.Zero(t, s.rows(t, "sessions"), "the earlier ones ended, and none started")
	assert.Equal(t, http.StatusUnauthorized, s.asBrowser(t, ada, http.MethodGet, "/api/v1/me", "").Code)
	assert.Equal(t, 10, s.rows(t, "recovery_codes"))
	requireRefusal(t, s.codeStep(t, old, home, oldProof, app.next(t)), http.StatusGone, "second_step_over")

	proof := decoded[gen.SecondStep](t, rec).Proof
	requireRefusal(t, s.codeStep(t, b, home, proof, app.wrong(t)), http.StatusUnprocessableEntity, "wrong_code")
	require.Equal(t, http.StatusOK, s.codeStep(t, b, home, proof, app.next(t)).Code)
	assert.True(t, s.twoStep(t, b).Enabled)
	assert.Equal(t, http.StatusAccepted, s.signInAs(t, newBrowser(), home, "ada@example.com", newPassword).Code)
}

func TestTurningItOffAsksForThePasswordAndACode(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	waiting := newBrowser()
	proof := s.passwordStep(t, waiting, home, "ada@example.com")
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, "not the password", app.next(t))), http.StatusUnprocessableEntity, "wrong_password")
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, app.wrong(t))), http.StatusUnprocessableEntity, "wrong_code")
	assert.True(t, s.twoStep(t, ada).Enabled)
	require.Equal(t, http.StatusNoContent, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, app.recovery[0])).Code)
	for _, table := range []string{"two_step", "recovery_codes", "second_steps"} {
		assert.Zero(t, s.rows(t, table), table)
	}
	assert.Equal(t, gen.TwoStep{}, s.twoStep(t, ada))
	requireRefusal(t, s.codeStep(t, waiting, home, proof, app.next(t)), http.StatusGone, "second_step_over")
	assert.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, "ada@example.com", testPassword).Code)
}

func TestNewRecoveryCodesReplaceTheOthers(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	replace := func(password, code string) *httptest.ResponseRecorder {
		return s.asBrowser(t, ada, http.MethodPost, twoStepCodesPath, withPasswordAndCode(t, password, code))
	}
	requireRefusal(t, replace("not the password", app.next(t)), http.StatusUnprocessableEntity, "wrong_password")
	requireRefusal(t, replace(testPassword, app.recovery[0]), http.StatusUnprocessableEntity, "wrong_code")
	rec := replace(testPassword, app.next(t))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	fresh := decoded[gen.RecoveryCodes](t, rec).RecoveryCodes
	assert.Len(t, fresh, 10)
	b := newBrowser()
	proof := s.passwordStep(t, b, home, "ada@example.com")
	requireRefusal(t, s.codeStep(t, b, home, proof, app.recovery[0]), http.StatusUnprocessableEntity, "wrong_code")
	assert.Equal(t, http.StatusOK, s.codeStep(t, b, home, proof, fresh[0]).Code)
}

// What the member's own password is asked again for asks for no code.
func TestThePasswordAskedAgainAsksForNoCode(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	require.Equal(t, http.StatusCreated, s.createToken(t, ada, testPassword).Code)
	membersAPI{s, ada.session()}.invite(t, "Kim", "kim@example.com")
	waiting := newBrowser()
	proof := s.passwordStep(t, waiting, home, "ada@example.com")
	rec := s.asBrowser(t, ada, http.MethodPut, "/api/v1/me/password", jsonFields(t, map[string]string{"password": testPassword, "new_password": newPassword}))
	ada.learn(rec)
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assert.True(t, s.twoStep(t, ada).Enabled, "a new password keeps it on, and this browser signed in")
	requireRefusal(t, s.codeStep(t, waiting, home, proof, app.next(t)), http.StatusGone, "second_step_over")
}

func (s appStack) turnOffFor(t *testing.T, b *browser, member uuid.UUID, password string) *httptest.ResponseRecorder {
	t.Helper()
	return s.asBrowser(t, b, http.MethodPost, "/api/v1/members/"+member.String()+"/two-step-removal", withPassword(t, password))
}

func TestTheOwnerTurnsItOffForAMember(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	lou := s.invitedMember(t, ada, "Lou", "lou@example.com")
	adaID, kimID := s.idOf(t, ada), s.idOf(t, kim)
	shown := func() map[string]*bool {
		out := map[string]*bool{}
		for _, m := range (membersAPI{s, lou.session()}).members(t) {
			out[m.Name] = m.TwoStepSignIn
		}
		return out
	}
	requireRefusal(t, s.turnOffFor(t, ada, kimID, testPassword), http.StatusConflict, "two_step_off")
	s.turnOnTwoStep(t, kim)
	s.turnOnTwoStep(t, ada)
	yes := true
	assert.Equal(t, map[string]*bool{"Ada": &yes, "Kim": &yes, "Lou": nil}, shown())

	requireRefusal(t, s.turnOffFor(t, lou, kimID, testPassword), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, s.turnOffFor(t, kim, adaID, testPassword), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, s.turnOffFor(t, ada, adaID, testPassword), http.StatusConflict, "own_two_step")
	requireRefusal(t, s.turnOffFor(t, ada, uuid.New(), testPassword), http.StatusNotFound, "member_not_found")
	requireRefusal(t, s.turnOffFor(t, ada, kimID, "not the password"), http.StatusUnprocessableEntity, "wrong_password")
	assert.True(t, s.twoStep(t, kim).Enabled)

	require.Equal(t, http.StatusNoContent, s.turnOffFor(t, ada, kimID, testPassword).Code)
	assert.False(t, s.twoStep(t, kim).Enabled, "still signed in, and off")
	assert.Equal(t, map[string]*bool{"Ada": &yes, "Kim": nil, "Lou": nil}, shown())
	assert.Equal(t, 10, s.rows(t, "recovery_codes"), "the owner's stay")
	assert.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, "kim@example.com", testPassword).Code)
	line := s.logs.One("two-step sign-in turned off by the owner")
	assert.Equal(t, kimID.String(), line.Str(observability.KeyMemberID))
}

func TestTheOwnersResetsAreLimited(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kimID := s.idOf(t, s.invitedMember(t, ada, "Kim", "kim@example.com"))
	on := func() {
		_, err := s.owner.Exec(t.Context(), `INSERT INTO two_step (member_id, secret, created_at, confirmed_at) VALUES ($1, $2, now(), now())`, kimID, make([]byte, 20))
		require.NoError(t, err)
	}
	for range 10 {
		on()
		require.Equal(t, http.StatusNoContent, s.turnOffFor(t, ada, kimID, testPassword).Code)
	}
	on()
	requireRefusal(t, s.turnOffFor(t, ada, kimID, testPassword), http.StatusTooManyRequests, "too_many_requests")
	s.clock.Advance(time.Hour)
	assert.Equal(t, http.StatusNoContent, s.turnOffFor(t, ada, kimID, testPassword).Code)
}

// A former owner whose request was on its way changes nothing any more.
func TestTheOwnersResetWaitsForAHandover(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim, lou := s.invitedMember(t, ada, "Kim", "kim@example.com"), s.invitedMember(t, ada, "Lou", "lou@example.com")
	s.turnOnTwoStep(t, kim)
	adaID, kimID, louID := s.idOf(t, ada), s.idOf(t, kim), s.idOf(t, lou)
	rec := s.during(t, func(ctx context.Context) error { return s.handOverIn(ctx, adaID, louID) },
		func() *httptest.ResponseRecorder { return s.turnOffFor(t, ada, kimID, testPassword) })
	requireRefusal(t, rec, http.StatusForbidden, "not_household_owner")
	assert.True(t, s.twoStep(t, kim).Enabled)
}

// A sign-in that was under way when two-step sign-in was turned on waits for the
// change, and is then asked for the code.
func TestASignInRacingTheTurningOn(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	id := s.idOf(t, s.newMember(t, "ada@example.com"))
	before := s.rows(t, "sessions")
	rec := s.during(t, func(ctx context.Context) error {
		if err := postgres.NewMemberRepository().HoldExclusive(ctx, id); err != nil {
			return err
		}
		if err := postgres.NewTwoStepRepository().PutSetup(ctx, id, make([]byte, 20), s.clock.Now(), s.clock.Now().Add(time.Minute)); err != nil {
			return err
		}
		return postgres.NewTwoStepRepository().Confirm(ctx, id, 1, s.clock.Now())
	}, func() *httptest.ResponseRecorder {
		return s.signInAs(t, newBrowser(), home, "ada@example.com", testPassword)
	})
	assert.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	assert.Equal(t, before, s.rows(t, "sessions"))
}

// The device a sign-in began on was forgotten before the code came.
func TestTheCodeOfAForgottenDevice(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	b := newBrowser()
	require.Equal(t, http.StatusOK, s.codeStep(t, b, home, s.passwordStep(t, b, home, "ada@example.com"), app.next(t)).Code)
	device := s.deviceIDOf(t, b)
	proof := s.passwordStep(t, b, home, "ada@example.com")
	require.Equal(t, http.StatusNoContent, s.asBrowser(t, ada, http.MethodDelete, "/api/v1/devices/"+device.String(), "").Code)
	requireRefusal(t, s.codeStep(t, b, home, proof, app.next(t)), http.StatusGone, "second_step_over")
}

func TestDeletingAnAccountDeletesItsTwoStepSignIn(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	s.turnOnTwoStep(t, kim)
	b := newBrowser()
	s.passwordStep(t, b, home, "kim@example.com")
	require.Equal(t, http.StatusNoContent, s.deleteAccount(t, kim, testPassword).Code)
	for _, table := range []string{"two_step", "recovery_codes", "second_steps"} {
		assert.Zero(t, s.rows(t, table), table)
	}
}

// Agents neither see nor change any of it, and a member's agent works as before.
func TestAgentsHaveNoPartInTwoStepSignIn(t *testing.T) {
	t.Parallel()
	for _, tool := range toolcatalog.All() {
		for _, word := range []string{"two_step", "second_step", "recovery", "sign_in"} {
			assert.NotContains(t, tool.Name, word)
		}
	}
	s, ada, _ := withTwoStep(t, proxiedConfig())
	token := agentsAPI{s, ada.session()}.create(t, `{"name":"Agent","access":"read_write"}`)
	base := s.served(t)
	failed, answer := useTool(t, agent(t, base, token.Secret), "list_members", nil)
	assert.False(t, failed, answer)
	assert.Contains(t, answer, "Ada")
	assert.NotContains(t, answer, "two_step")
	for _, path := range []string{twoStepPath, "/api/v1/me"} {
		assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodGet, path, "", "Authorization", "Bearer "+token.Secret).Code)
	}
}

// The member's screens and the household's follow, and no secret, code or email
// is in a log line or an event.
func TestWhatTwoStepSignInTells(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	owner, member := s.open(t, ada.session()), s.open(t, kim.session())
	var told []string
	until := func(l *liveClient, typ string) {
		for {
			m := l.next(t)
			told = append(told, string(m.raw))
			if m.typ == typ {
				return
			}
		}
	}
	app := s.turnOnTwoStep(t, kim)
	until(member, "me.updated")
	until(member, "members.changed")
	until(owner, "members.changed")
	rec := s.asBrowser(t, kim, http.MethodPost, twoStepCodesPath, withPasswordAndCode(t, testPassword, app.next(t)))
	require.Equal(t, http.StatusOK, rec.Code)
	secrets := append([]string{app.key}, app.recovery...)
	secrets = append(secrets, decoded[gen.RecoveryCodes](t, rec).RecoveryCodes...)
	until(member, "me.updated")
	b := newBrowser()
	proof := s.passwordStep(t, b, home, "kim@example.com")
	secrets = append(secrets, proof, b.cookies[api.SecondStepCookieName].Value)
	wrong, right := app.wrong(t), secrets[len(secrets)-3]
	requireRefusal(t, s.codeStep(t, b, home, proof, wrong), http.StatusUnprocessableEntity, "wrong_code")
	require.Equal(t, http.StatusOK, s.codeStep(t, b, home, proof, right).Code)
	until(member, "me.updated")
	require.Equal(t, http.StatusNoContent, s.turnOffFor(t, ada, s.idOf(t, kim), testPassword).Code)
	until(member, "me.updated")
	until(owner, "members.changed")
	app = s.turnOnTwoStep(t, kim)
	secrets = append(append(secrets, app.key), app.recovery...)
	last := app.next(t)
	require.Equal(t, http.StatusNoContent, s.asBrowser(t, kim, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, last)).Code)
	until(owner, "members.changed")

	for msg, n := range map[string]int{
		"two-step sign-in turned on": 2, "two-step sign-in turned off": 1, "two-step sign-in turned off by the owner": 1,
		"recovery codes replaced": 1, "recovery code used": 1,
	} {
		lines := s.logs.Find(msg)
		assert.Len(t, lines, n, msg)
		for _, l := range lines {
			assert.Equal(t, "INFO", l.Level)
			assert.NotEmpty(t, l.Str(observability.KeyMemberID))
		}
	}
	logs, events := s.logs.Text(), strings.Join(told, "\n")
	for _, secret := range secrets {
		for _, form := range []string{secret, strings.ReplaceAll(secret, "-", "")} {
			assert.NotContains(t, logs, form)
			assert.NotContains(t, events, form)
		}
	}
	assert.NotContains(t, logs, "kim@example.com")
	assert.NotContains(t, logs, "otpauth")
}

// Resetting a store demo takes it away with the rest.
func TestAResetOfADemoTurnsItOff(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoStore))
	owner := s.visitor(t, demoOwner)
	s.turnOnTwoStep(t, owner)
	s.passwordStep(t, newBrowser(), home, demoOwner)
	s.clock.Advance(24*time.Hour + time.Minute)
	_, err := s.demo.ResetIfDue(t.Context())
	require.NoError(t, err)
	assert.Zero(t, s.rows(t, "two_step"))
	assert.False(t, s.twoStep(t, s.visitor(t, demoOwner)).Enabled)
}

// The command of the server works with the database's address alone.
func TestTheServersCommandTurnsItOff(t *testing.T) { //nolint:paralleltest // it sets the environment
	s, ada, _ := withTwoStep(t, proxiedConfig())
	run := func(args ...string) (string, *logtest.Recorder, error) {
		logger, logs := logtest.New(t)
		level := new(slog.LevelVar)
		cmd := newRootCmd("t", level)
		var out bytes.Buffer
		cmd.SetOut(&out)
		cmd.SetErr(&out)
		cmd.SetArgs(append([]string{"two-step-off"}, args...))
		err := cmd.ExecuteContext(observability.WithLogger(t.Context(), logger))
		return out.String(), logs, err
	}
	appURL := testdb.AppURL(t, s.owner.Config().ConnString())
	t.Setenv("HOMEGANIZR_DATABASE_URL", "")
	_, _, err := run("ada@example.com")
	require.ErrorContains(t, err, "database-url")
	t.Setenv("HOMEGANIZR_DATABASE_URL", appURL)
	_, _, err = run()
	require.Error(t, err)
	for email, want := range map[string]string{"nobody@example.com": "no member", "no-address": "not an email address"} {
		out, logs, err := run(email)
		require.ErrorContains(t, err, want)
		assert.Contains(t, observability.Err(err).Value.String(), want, "what the person who ran it reads")
		assert.NotContains(t, err.Error()+logs.Text()+out, email)
	}
	assert.True(t, s.twoStep(t, ada).Enabled)

	out, logs, err := run(" Ada@Example.com ")
	require.NoError(t, err)
	assert.Contains(t, out, "Two-step sign-in is now off")
	assert.Equal(t, s.idOf(t, ada).String(), logs.One("two-step sign-in turned off by the server command").Str(observability.KeyMemberID))
	assert.NotContains(t, strings.ToLower(logs.Text()), "ada@example.com")
	assert.False(t, s.twoStep(t, ada).Enabled, "off, and still signed in")
	assert.Zero(t, s.rows(t, "recovery_codes"))
	_, _, err = run("ada@example.com")
	require.ErrorContains(t, err, "already off")
}

// wrongFrom gives one wrong code at sign-in from an address, after the right
// password, and returns the answer.
func (s appStack) wrongFrom(t *testing.T, app authenticator, addr, password string) *httptest.ResponseRecorder {
	t.Helper()
	b := newBrowser()
	rec := s.signInAs(t, b, addr, "ada@example.com", password)
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	return s.codeStep(t, b, addr, decoded[gen.SecondStep](t, rec).Proof, app.wrong(t))
}

// Whoever knows the password cannot guess codes for as long as they like: not
// from many addresses, not slowly, not through a new password.
func TestCodesOfTheAppWaitAfterTenWrongOnes(t *testing.T) {
	t.Parallel()
	s, ada, app := withTwoStep(t, proxiedConfig())
	s.clock.Advance(2 * time.Hour)
	addr := func(i int) string { return fmt.Sprintf("203.0.113.%d", i%250+1) }
	const free = 10
	for i := range free - 1 {
		requireRefusal(t, s.wrongFrom(t, app, addr(i), testPassword), http.StatusUnprocessableEntity, "wrong_code")
	}
	// The forms of Me count with the sign-ins.
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, twoStepOffPath, withPasswordAndCode(t, testPassword, app.wrong(t))), http.StatusUnprocessableEntity, "wrong_code")

	// Everywhere, the right code waits too, and the proof is still good.
	b := newBrowser()
	proof := s.passwordStep(t, b, home, "ada@example.com")
	for range 6 {
		rec := s.codeStep(t, b, home, proof, app.next(t))
		requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_codes")
		assert.NotEmpty(t, rec.Header().Get("Retry-After"))
	}
	remembered := ada.devicesOnly()
	requireRefusal(t, s.codeStep(t, remembered, home, s.passwordStep(t, remembered, home, "ada@example.com"), app.next(t)), http.StatusTooManyRequests, "too_many_codes")
	for _, path := range []string{twoStepOffPath, twoStepCodesPath} {
		requireRefusal(t, s.asBrowser(t, ada, http.MethodPost, path, withPasswordAndCode(t, testPassword, app.next(t))), http.StatusTooManyRequests, "too_many_codes")
	}
	// A recovery code never waits, and leaves the count as it is.
	assert.Equal(t, http.StatusOK, s.codeStep(t, b, home, proof, app.recovery[0]).Code)

	// Three days of guessing at every chance: the waits grow to a day.
	judged := 0
	for i := range 3 * 24 * 4 {
		s.clock.Advance(15 * time.Minute)
		if s.wrongFrom(t, app, addr(i), testPassword).Code == http.StatusUnprocessableEntity {
			judged++
		}
	}
	assert.Equal(t, 8, judged)

	// A new password does not start it again; a right code does.
	s.askedReset(t, "ada@example.com")
	b = newBrowser()
	rec := s.resetPassword(t, resetToken(t, s.mailbox.receive(t)), newPassword)
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	b.learn(rec)
	requireRefusal(t, s.codeStep(t, b, home, decoded[gen.SecondStep](t, rec).Proof, app.next(t)), http.StatusTooManyRequests, "too_many_codes")
	s.clock.Advance(24 * time.Hour)
	b = newBrowser()
	rec = s.signInAs(t, b, home, "ada@example.com", newPassword)
	require.Equal(t, http.StatusOK, s.codeStep(t, b, home, decoded[gen.SecondStep](t, rec).Proof, app.next(t)).Code)
	for i := range free {
		requireRefusal(t, s.wrongFrom(t, app, addr(100+i), newPassword), http.StatusUnprocessableEntity, "wrong_code")
	}
}

// Codes sent together, each with a proof of its own, are not more than ten.
func TestWrongCodesOfManyProofsSentTogether(t *testing.T) {
	t.Parallel()
	s, _, app := withTwoStep(t, proxiedConfig())
	const racers = 16
	browsers, proofs := make([]*browser, racers), make([]string, racers)
	at := func(i int) string { return fmt.Sprintf("198.51.100.%d", i+1) }
	for i := range racers {
		browsers[i] = newBrowser()
		proofs[i] = s.passwordStep(t, browsers[i], at(i), "ada@example.com")
	}
	wrong, statuses := app.wrong(t), make([]int, racers)
	var wg sync.WaitGroup
	for i := range racers {
		wg.Go(func() { statuses[i] = s.codeStep(t, browsers[i], at(i), proofs[i], wrong).Code })
	}
	wg.Wait()
	judged := 0
	for _, status := range statuses {
		if status == http.StatusUnprocessableEntity {
			judged++
		} else {
			assert.Equal(t, http.StatusTooManyRequests, status)
		}
	}
	assert.Equal(t, 10, judged)
}

// The pauses that wrong passwords start, a stranger's or the member's own, do not
// hold back the code after the link of a forgotten password.
func TestTheResetLinkGoesRoundThePausesOfWrongPasswords(t *testing.T) {
	t.Parallel()
	cfg := proxiedConfig()
	cfg.SignIn.EmailLimit = 8
	s, ada, app := withTwoStep(t, cfg)
	for range service.PairThreshold {
		requireRefusal(t, s.signInAs(t, newBrowser(), home, "ada@example.com", "guess"), http.StatusUnauthorized, "invalid_credentials")
	}
	for i := range 4 {
		s.signInAs(t, newBrowser(), fmt.Sprintf("203.0.113.%d", i+1), "ada@example.com", "guess")
	}
	for _, addr := range []string{home, "203.0.113.99"} {
		requireRefusal(t, s.signInAs(t, newBrowser(), addr, "ada@example.com", testPassword), http.StatusTooManyRequests, "too_many_attempts")
	}
	s.askedReset(t, "ada@example.com")
	b := ada.devicesOnly()
	rec := s.resetPassword(t, resetToken(t, s.mailbox.receive(t)), newPassword)
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	b.learn(rec)
	proof := decoded[gen.SecondStep](t, rec).Proof
	requireRefusal(t, s.codeStep(t, b, home, proof, app.wrong(t)), http.StatusUnprocessableEntity, "wrong_code")
	assert.Equal(t, http.StatusOK, s.codeStep(t, b, home, proof, app.next(t)).Code)
}

// With two-step sign-in, a new password is not a sign-in: the session still ends
// 90 days after the last code.
func TestANewPasswordDoesNotMakeTheSessionYounger(t *testing.T) {
	t.Parallel()
	s, ada, _ := withTwoStep(t, proxiedConfig())
	born := func() (at time.Time) {
		require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT created_at FROM sessions`).Scan(&at))
		return at
	}
	before := born()
	s.clock.Advance(5 * 24 * time.Hour)
	rec := s.asBrowser(t, ada, http.MethodPut, "/api/v1/me/password", jsonFields(t, map[string]string{"password": testPassword, "new_password": newPassword}))
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assert.True(t, before.Equal(born()))
}
