package service

import (
	"context"
	"crypto/sha256"
	"errors"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The limits on using an emailed link (an invite, a password reset).
const (
	linkAttemptWindow = time.Hour
	linkTokenAttempts = 10
	linkAddressTries  = 20
	linkNetworkTries  = 200
)

// windowLimit is one fixed-window counter: max hits on key within window.
type windowLimit struct {
	key    []byte
	max    int
	window time.Duration
	// protected: the key names something that exists (the household, a live
	// link), so its row is never evicted (ceiling.go). It counts against the
	// ceiling and needs room like any other.
	protected bool
}

// rateLimitKey is the key a fixed-window counter is stored under.
func rateLimitKey(limit, value string) []byte {
	sum := sha256.Sum256([]byte("homeganizr rate limit\x00" + limit + "\x00" + value))
	return sum[:]
}

func networkLimits(namespace string, client Client, addressMax, networkMax int, window time.Duration) []windowLimit {
	limits := make([]windowLimit, 0, 2)
	if client.Network != "" {
		limits = append(limits, windowLimit{key: rateLimitKey(namespace+"_network", client.Network), max: networkMax, window: window})
	}
	return append(limits, windowLimit{key: rateLimitKey(namespace, client.Address), max: addressMax, window: window})
}

// checkLimits counts one hit on each of limits, in order, and refuses with a
// *TooManyError at the first one that is past its maximum. A refused hit stays
// counted.
func (s *AccountService) checkLimits(ctx context.Context, limit string, limits []windowLimit) error {
	now := s.now()
	full, err := s.roomFor(ctx, limit, now, limits)
	if err != nil {
		return err
	}
	var retry time.Duration
	var created int64
	err = s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		retry, created = 0, 0
		for _, l := range limits {
			wait, _, err := s.hitLimit(ctx, limit, l, now, full, &created)
			if err != nil {
				return err
			}
			if wait > 0 {
				retry = wait
				break
			}
		}
		return nil
	})
	if err != nil {
		return err
	}
	s.ceiling.added(tableRateLimits, limit, created)
	if retry > 0 {
		return &TooManyError{Limit: limit, RetryAfter: retry}
	}
	return nil
}

// hitLimit counts one hit on limit. It returns how long to wait when the hit
// is past the maximum (zero when it is not), and the start of the window the
// hit was counted in, so that it can be given back
// (RateLimitRepository.GiveBack).
func (s *AccountService) hitLimit(ctx context.Context, scope string, limit windowLimit, now time.Time, full bool, created *int64) (time.Duration, time.Time, error) {
	var w store.RateWindow
	var err error
	if full {
		// The flow is full and no room could be made (roomFor): only a
		// counter that exists is counted, protected or not.
		w, err = s.RateLimits.HitExisting(ctx, limit.key, now, limit.window)
		if errors.Is(err, store.ErrNotFound) {
			return 0, time.Time{}, &TooManyError{Limit: scope, RetryAfter: s.ceiling.retryAfter(now)}
		}
	} else {
		w, err = s.RateLimits.Hit(ctx, limit.key, scope, limit.protected, now, limit.window)
		if err == nil && w.Created {
			*created += 1
		}
	}
	if err != nil {
		return 0, time.Time{}, err
	}
	if w.Hits <= limit.max {
		return 0, w.Start, nil
	}
	return max(time.Second, w.Start.Add(limit.window).Sub(now)), w.Start, nil
}
