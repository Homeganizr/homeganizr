package service

import (
	"context"
	"sync"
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

// What a request limit counts by (requestLimit.per).
const (
	perAddress   = "address"
	perNetwork   = "network"
	perLink      = "link"
	perMailbox   = "mailbox"
	perHousehold = "household"
	perMember    = "member"
)

// requestLimit allows max requests within window, which starts at the first
// one, for each value of what it counts by.
type requestLimit struct {
	// name is what the refusal names (TooManyError.Limit).
	name       string
	per, value string
	max        int
	window     time.Duration
}

// clientLimits are the limits on the network a request comes from, its IPv6
// /48 first when it has one.
func clientLimits(name string, client Client, addressMax, networkMax int, window time.Duration) []requestLimit {
	var limits []requestLimit
	if client.Network != "" {
		limits = append(limits, requestLimit{name: name, per: perNetwork, value: client.Network, max: networkMax, window: window})
	}
	return append(limits, requestLimit{name: name, per: perAddress, value: client.Address, max: addressMax, window: window})
}

// linkLimit is the limit on the tries at using the emailed link whose token
// has the hash.
func linkLimit(name string, tokenHash []byte) requestLimit {
	return requestLimit{name: name, per: perLink, value: string(tokenHash), max: linkTokenAttempts, window: linkAttemptWindow}
}

// requestLimiter counts requests against limits, in the shared store, or in
// memory without one or while it cannot be reached. Each service that needs
// one has its own, so that a flood through one endpoint makes room at the
// expense of its own counts only.
type requestLimiter struct {
	shared store.LimitStore
	memory *requestCounter
	// group names the limiter in the shared store.
	group string
}

func newRequestLimiter(shared store.LimitStore, group string) *requestLimiter {
	return &requestLimiter{shared: shared, memory: newRequestCounter(maxCounters), group: group}
}

// count is requestCounter's.
func (r *requestLimiter) count(ctx context.Context, now time.Time, limits ...requestLimit) (giveBack func(), err error) {
	if r.shared == nil {
		return r.memory.count(now, limits...)
	}
	shared := make([]store.RequestLimit, len(limits))
	for i, l := range limits {
		shared[i] = store.RequestLimit{Name: l.name, By: l.per, Value: l.value, Max: l.max, Window: l.window}
	}
	windows, refused, wait, err := r.shared.CountRequest(ctx, now, r.group, shared)
	if err != nil {
		return r.memory.count(now, limits...)
	}
	if refused >= 0 {
		return nil, &TooManyError{Limit: limits[refused].name, RetryAfter: max(time.Second, wait)}
	}
	// When the store has gone meanwhile the request stays counted there, until
	// its window ends; the store logs that it went.
	return func() { _ = r.shared.GiveBackRequest(ctx, r.group, shared, windows) }, nil
}

// requestCounter counts requests against limits in the memory of this process.
type requestCounter struct {
	mu      sync.Mutex
	windows *counterMemory[requestKey, requestWindow]
}

type requestKey struct {
	name, per, value string
	window           time.Duration
}

type requestWindow struct {
	start, end time.Time
	requests   int
}

func (w requestWindow) over(now time.Time) bool { return !now.Before(w.end) }

func newRequestCounter(size int) *requestCounter {
	return &requestCounter{windows: newCounterMemory[requestKey](size, requestWindow.over)}
}

// count counts one request against every one of limits, or against none: at
// the first that is used up it returns a *TooManyError. giveBack takes the
// request back from all of them.
func (c *requestCounter) count(now time.Time, limits ...requestLimit) (giveBack func(), err error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	keys, windows := make([]requestKey, len(limits)), make([]requestWindow, len(limits))
	for i, l := range limits {
		keys[i] = requestKey{name: l.name, per: l.per, value: l.value, window: l.window}
		w, ok := c.windows.get(keys[i])
		if !ok || w.over(now) {
			w = requestWindow{start: now, end: now.Add(l.window)}
		}
		if w.requests >= l.max {
			return nil, &TooManyError{Limit: l.name, RetryAfter: max(time.Second, w.end.Sub(now))}
		}
		w.requests++
		windows[i] = w
	}
	for i, key := range keys {
		c.windows.put(key, windows[i], now)
	}
	return func() { c.giveBack(keys, windows) }, nil
}

// giveBack takes one request back from each window it was counted in, unless
// that window is over and another has started.
func (c *requestCounter) giveBack(keys []requestKey, counted []requestWindow) {
	c.mu.Lock()
	defer c.mu.Unlock()
	for i, key := range keys {
		w, ok := c.windows.get(key)
		if !ok || !w.start.Equal(counted[i].start) {
			continue
		}
		if w.requests--; w.requests <= 0 {
			c.windows.drop(key)
			continue
		}
		c.windows.set(key, w)
	}
}
