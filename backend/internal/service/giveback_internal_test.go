package service

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// A give-back takes back one try; it must never take back a try that another
// request counted in a count that started again meanwhile.

// signInCountedThen starts a sign-in whose only hashing slot is taken, waits
// until its try is counted on its three keys (the address, the pair and the
// email; no network), and returns what ends it: cancel
// ends its wait, and done reports its answer. Nothing sleeps: the saves signal.
func (u *uncheckedStack) signInCountedThen(t *testing.T, addr string) (cancel func(), done func() error) {
	t.Helper()
	counted := make(chan struct{}, 8)
	u.th.mu.Lock()
	u.th.onSave = func() { counted <- struct{}{} }
	u.th.mu.Unlock()
	ctx, stop := context.WithCancel(t.Context())
	t.Cleanup(stop)
	result := make(chan error, 1)
	go func() {
		_, err := u.s.SignIn(ctx, uncheckedEmail, "wrong guess", Client{Address: addr})
		result <- err
	}()
	for range 3 {
		select {
		case <-counted:
		case err := <-result:
			if err != nil {
				t.Fatalf("the sign-in ended before it was counted: %v", err)
			}
		case <-time.After(10 * time.Second):
			t.Fatal("the try was not counted")
		}
	}
	return stop, func() error {
		select {
		case err := <-result:
			return err
		case <-time.After(10 * time.Second):
			t.Fatal("the sign-in did not end")
			return nil
		}
	}
}

// seedEmailRow gives the member's email a count of failures, in a window that
// ends in a few seconds.
func (u *uncheckedStack) seedEmailRow(failures int) {
	key := throttleKey(throttleEmail, uncheckedEmail)
	since, last := u.clock().Add(-time.Hour+5*time.Second), u.clock().Add(-time.Second)
	u.th.rows[string(key)] = store.Throttle{Key: key, Failures: failures, CountingSince: &since, LastFailureAt: &last, Protected: true}
}

// A try held waiting for a hashing slot across the end of the email's window
// is given back after another try counted in the new window: the new count
// keeps that try, which was compared.
func TestAGivenBackTryDoesNotLowerTheCountOfANewWindow(t *testing.T) {
	u := newUncheckedStack(t, nil)
	u.seedEmailRow(5)
	u.hold(t)

	cancelFirst, firstDone := u.signInCountedThen(t, "192.0.2.10")
	require.Equal(t, 6, u.failures(throttleEmail, uncheckedEmail), "the waiting try is counted")
	u.advance(10 * time.Second) // the window has ended
	u.signInCountedThen(t, "198.51.100.10")
	require.Equal(t, 1, u.failures(throttleEmail, uncheckedEmail), "the new window holds one try")

	cancelFirst() // the first try is given back, in the new window
	require.ErrorIs(t, firstDone(), context.Canceled)

	assert.Equal(t, 1, u.failures(throttleEmail, uncheckedEmail), "the second try is still counted")
}

// The same when the row was swept and made again by another try.
func TestAGivenBackTryDoesNotLowerTheCountOfARowMadeAgain(t *testing.T) {
	u := newUncheckedStack(t, nil)
	u.seedEmailRow(5)
	u.hold(t)

	cancelFirst, firstDone := u.signInCountedThen(t, "192.0.2.10")
	u.th.mu.Lock()
	delete(u.th.rows, string(throttleKey(throttleEmail, uncheckedEmail))) // swept
	u.th.mu.Unlock()
	u.advance(time.Second)
	u.signInCountedThen(t, "198.51.100.10")
	require.Equal(t, 1, u.failures(throttleEmail, uncheckedEmail), "the new row holds one try")

	cancelFirst()
	require.ErrorIs(t, firstDone(), context.Canceled)

	assert.Equal(t, 1, u.failures(throttleEmail, uncheckedEmail), "the second try is still counted")
}

// A device's count can start again between the count and the give-back (a
// right password on a parallel request clears it, and another try counts): the
// give-back leaves the new count alone.
func TestAGivenBackTryDoesNotLowerTheNewCountOfARememberedDevice(t *testing.T) {
	u := newUncheckedStack(t, nil)
	u.hold(t)
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	counted := make(chan struct{}, 2)
	u.devices.onSave = func() { counted <- struct{}{} }
	result := make(chan error, 1)
	go func() { result <- u.signIn(u.remembered(t, ctx)) }()
	<-counted
	require.Equal(t, 1, u.devices.tries().Failures)
	// Another request: a right password clears the count, then a try counts.
	u.advance(time.Second)
	u.devices.restart(countTry(forgetTries(u.devices.tries()), u.clock(), deviceRule))

	cancel()
	require.ErrorIs(t, <-result, context.Canceled)

	assert.Equal(t, 1, u.devices.tries().Failures, "the other try is still counted")
}

func TestAGivenBackPasswordAskedAgainDoesNotLowerTheNewCountOfTheDevice(t *testing.T) {
	u := newUncheckedStack(t, nil)
	u.hold(t)
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	counted := make(chan struct{}, 2)
	u.devices.onSave = func() { counted <- struct{}{} }
	result := make(chan error, 1)
	go func() { result <- u.s.ConfirmPassword(signedInAs(ctx), "correct horse") }()
	<-counted
	require.Equal(t, 1, u.devices.tries().Failures)
	u.advance(time.Second)
	u.devices.restart(countTry(forgetTries(u.devices.tries()), u.clock(), deviceRule))

	cancel()
	require.ErrorIs(t, <-result, context.Canceled)

	assert.Equal(t, 1, u.devices.tries().Failures, "the other try is still counted")
}

func signedInAs(ctx context.Context) context.Context {
	return auth.With(ctx, auth.Identity{MemberID: signInMemberID, HouseholdID: signInHousehold, SessionKey: []byte("session")})
}

// A give-back that fails on a remembered device or on a password asked again
// is logged once at Warn, with ids and no email; the answer is still the
// check's own error.
func TestAFailedGiveBackOnADeviceIsLoggedAtWarn(t *testing.T) {
	cases := map[string]struct {
		message string
		run     func(u *uncheckedStack, ctx context.Context) error
	}{
		"a remembered device": {"sign-in try not given back", func(u *uncheckedStack, ctx context.Context) error {
			return u.signIn(u.remembered(t, ctx))
		}},
		"a password asked again": {"password try not given back", func(u *uncheckedStack, ctx context.Context) error {
			return u.s.ConfirmPassword(signedInAs(ctx), "correct horse")
		}},
	}
	for name, c := range cases {
		t.Run(name, func(t *testing.T) {
			u := newUncheckedStack(t, nil)
			u.hold(t)
			logger, logs := logtest.New(t)
			ctx, cancel := context.WithCancel(observability.WithLogger(t.Context(), logger))
			defer cancel()
			u.devices.onSave = func() {
				u.devices.failSaves(errors.New("connection lost")) // the give-back will fail
				cancel()
			}

			err := c.run(u, ctx)

			require.ErrorIs(t, err, context.Canceled, "the answer is the check's own error")
			warn := logs.One(c.message)
			assert.Equal(t, "WARN", warn.Level)
			assert.NotContains(t, logs.Text(), uncheckedEmail)
			assert.Equal(t, 1, u.devices.tries().Failures, "the try stays counted")
		})
	}
}

// A try the hashing queue refuses is given back although the client has gone
// away meanwhile, and the answer is the refusal.
func TestARefusedSignInIsGivenBackAfterTheClientLeft(t *testing.T) {
	u := newUncheckedStack(t, nil)
	u.passwords.cfg.MaxPerClient = 1
	release, err := u.passwords.Admit(uncheckedAddress)
	require.NoError(t, err)
	defer release()
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	var saved atomic.Int32
	u.th.onSave = endAfter(4, &saved, cancel)

	err = u.signIn(ctx)

	var tooMany *TooManyError
	require.ErrorAs(t, err, &tooMany)
	require.Error(t, ctx.Err())
	assert.Zero(t, u.failures(throttlePair, uncheckedEmail, uncheckedAddress), "the pair")
	assert.Zero(t, u.failures(throttleEmail, uncheckedEmail), "the email")
	assert.Equal(t, 1, u.failures(throttleAddress, uncheckedAddress), "the address stays counted")
}
