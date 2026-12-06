package service

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

var t0 = time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)

// tries counts n wrong tries, one second apart, from at.
func tries(th repository.Throttle, at time.Time, n, threshold int) (repository.Throttle, time.Time) {
	for range n {
		th = countTry(th, at, threshold)
		at = at.Add(time.Second)
	}
	return th, at
}

func TestThePauseStartsAtTheThreshold(t *testing.T) {
	th, at := tries(repository.Throttle{}, t0, EmailThreshold-1, EmailThreshold)
	assert.Zero(t, pausedFor(th, at), "four wrong tries: no pause")
	th = countTry(th, at, EmailThreshold)
	assert.Equal(t, FirstPause, pausedFor(th, at), "the fifth starts a one-minute pause")
	assert.Equal(t, 30*time.Second, pausedFor(th, at.Add(30*time.Second)))
	assert.Zero(t, pausedFor(th, at.Add(FirstPause)), "over after a minute")
}

func TestPausesGrowUpToFifteenMinutes(t *testing.T) {
	th := repository.Throttle{}
	at := t0
	var pauses []time.Duration
	for range 7 {
		th, at = tries(th, at, EmailThreshold-1, EmailThreshold)
		th = countTry(th, at, EmailThreshold)
		pauses = append(pauses, pausedFor(th, at))
		at = *th.BlockedUntil
	}
	assert.Equal(t, []time.Duration{time.Minute, 2 * time.Minute, 4 * time.Minute, 8 * time.Minute, MaxPause, MaxPause, MaxPause}, pauses)
}

func TestWrongTriesAreForgottenAfterAnHour(t *testing.T) {
	th, at := tries(repository.Throttle{}, t0, EmailThreshold, EmailThreshold)
	require.NotZero(t, th.Level)
	th, at = tries(th, at.Add(ForgetAfter), EmailThreshold-1, EmailThreshold)
	assert.Zero(t, pausedFor(th, at))
	th = countTry(th, at, EmailThreshold)
	assert.Equal(t, FirstPause, pausedFor(th, at), "the pauses start again from a minute")
}

func TestARightPasswordClearsTheEmailButNotTheAddress(t *testing.T) {
	th, at := tries(repository.Throttle{}, t0, 3, EmailThreshold)
	cleared := forgetTries(th)
	assert.Zero(t, cleared.Failures)
	assert.Nil(t, cleared.LastFailureAt)

	addr, _ := tries(repository.Throttle{}, at, 10, AddressThreshold)
	assert.Equal(t, 9, forgiveTry(addr).Failures, "only the right try is given back")
	assert.Zero(t, forgiveTry(repository.Throttle{}).Failures)
}

func TestKeysHoldNoEmail(t *testing.T) {
	k := throttleKey("email", "ada@example.com")
	assert.Len(t, k, 32)
	assert.NotContains(t, string(k), "ada")
	assert.NotEqual(t, k, throttleKey("address", "ada@example.com"), "kinds do not collide")
}
