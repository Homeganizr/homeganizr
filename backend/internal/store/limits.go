package store

import (
	"context"
	"time"
)

// LimitStore keeps the counts of the sign-in and mail limits outside the
// server's process, so that a restart does not forget them. The rules are the
// service's (service/tries.go, service/requestcounter.go), which passes them
// with each call and counts in its own memory whenever a call here fails.
//
// Each method is atomic: requests sent at the same moment, to one server or
// to several, cannot both pass a limit. now is the service's clock, to the
// microsecond.
type LimitStore interface {
	// CountTry counts one try under every one of limits and returns each count
	// before and after it. While one of them is paused it counts nothing and
	// returns how long that pause still lasts.
	CountTry(ctx context.Context, now time.Time, ladder TryLadder, limits []TryLimit) (counted []CountedTry, wait time.Duration, err error)
	// SettleTry takes a try that was counted back from its counts, or clears
	// them.
	SettleTry(ctx context.Context, settled []SettledTry) error
	// CountRequest counts one request against every one of limits and returns
	// when the window it was counted in started, for each. When one of them is
	// used up it counts nothing, and returns that limit's place in limits and
	// how long its window still lasts; refused is -1 otherwise.
	CountRequest(ctx context.Context, now time.Time, group string, limits []RequestLimit) (windows []time.Time, refused int, wait time.Duration, err error)
	// GiveBackRequest takes one request back from each window it was counted
	// in, unless that window is over and another has started.
	GiveBackRequest(ctx context.Context, group string, limits []RequestLimit, windows []time.Time) error
}

// TryLadder is how long the pauses are: First, then twice as long each time up
// to Max, the doubling capped at MaxLevel. A count is forgotten ForgetAfter
// its last try.
type TryLadder struct {
	First, Max, ForgetAfter time.Duration
	MaxLevel                int
}

// TryLimit is one of the counts of a try, and when it starts a pause: at
// Threshold tries, within Window unless that is zero.
type TryLimit struct {
	// By is what the count goes by, and Value whose it is.
	By, Value string
	Threshold int
	Window    time.Duration
	// Places, when not zero, keeps the counts of By at that many fixed places,
	// chosen by a hash of Value: they never make room for one another.
	Places int
}

// CountedTry is a count before and after a try.
type CountedTry struct{ Before, After Tries }

// SettledTry is a count of a try, and what becomes of it: cleared, or the try
// given back.
type SettledTry struct {
	Limit TryLimit
	CountedTry
	Clear bool
}

// RequestLimit allows Max requests within Window, which starts at the first
// one, to each Value of what the limit called Name counts by.
type RequestLimit struct {
	Name, By, Value string
	Max             int
	Window          time.Duration
}
