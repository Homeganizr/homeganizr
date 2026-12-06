package service

import (
	"crypto/sha256"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

// The rules for too many wrong sign-in tries (docs/product.md, "Too many
// wrong tries"). After EmailThreshold wrong tries in a row for one email, or
// AddressThreshold from one network address, further tries are refused for
// a pause: FirstPause at first, doubling each time up to MaxPause. An
// account is never locked for good: once the pause is over, a right password
// works as usual.
const (
	EmailThreshold   = 5
	AddressThreshold = 20
	FirstPause       = time.Minute
	MaxPause         = 15 * time.Minute
	// ForgetAfter is how long without a wrong try it takes for the count and
	// the length of the pauses to start again from zero. It is longer than
	// MaxPause, so the pauses can grow.
	ForgetAfter = time.Hour
)

// maxLevel caps the doubling, which reaches MaxPause long before.
const maxLevel = 8

// throttleKey is the key a throttle is stored under: a SHA-256 of its kind
// and value, so the table holds no email or address, and a key exists for an
// email whether or not a member has it.
func throttleKey(kind, value string) []byte {
	sum := sha256.Sum256([]byte("homeganizr sign-in throttle\x00" + kind + "\x00" + value))
	return sum[:]
}

// pausedFor is how long t still refuses tries at now, or zero.
func pausedFor(t repository.Throttle, now time.Time) time.Duration {
	if t.BlockedUntil == nil || !now.Before(*t.BlockedUntil) {
		return 0
	}
	return t.BlockedUntil.Sub(now)
}

// countTry counts one try against t before its password is checked, so that
// tries sent at the same moment cannot all slip in before the pause: the try
// that reaches threshold starts the pause. A try that then turns out right
// is given back (forgiveTry, forgetTries).
func countTry(t repository.Throttle, now time.Time, threshold int) repository.Throttle {
	if t.LastFailureAt == nil || now.Sub(*t.LastFailureAt) >= ForgetAfter {
		t.Failures, t.Level = 0, 0
	}
	t.Failures++
	at := now
	t.LastFailureAt = &at
	if t.Failures >= threshold {
		pause := min(FirstPause<<min(t.Level, maxLevel), MaxPause)
		until := now.Add(pause)
		t.BlockedUntil = &until
		t.Level = min(t.Level+1, maxLevel)
		t.Failures = 0
	}
	return t
}

// forgetTries clears an email's throttle after a right password: the wrong
// tries were no longer "in a row".
func forgetTries(t repository.Throttle) repository.Throttle {
	t.Failures, t.Level, t.BlockedUntil, t.LastFailureAt = 0, 0, nil, nil
	return t
}

// forgiveTry gives back the try counted for a right password, on a network
// address's throttle: other people's wrong tries from the same address
// still count.
func forgiveTry(t repository.Throttle) repository.Throttle {
	t.Failures = max(0, t.Failures-1)
	return t
}
