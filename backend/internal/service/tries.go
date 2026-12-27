package service

import (
	"context"
	"hash/maphash"
	"log/slog"
	"slices"
	"sync"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The rules for too many wrong sign-in tries (docs/product.md, "Too many
// wrong tries"). A wrong try is counted under three keys at once, four for
// an IPv6 address:
//   - an email from one network address (the pair): PairThreshold wrong tries
//     pause that email from that address only, so a stranger's wrong tries
//     do not pause the member on their own connection;
//   - a network address, whatever the emails: AddressThreshold wrong tries;
//   - an email, from every address together: EmailLimit wrong tries within
//     EmailWindow (AccountConfig), so that guessing spread over many
//     addresses is bounded too;
//   - for an IPv6 address, its /48 network (clientaddr.NetworkKey), whatever
//     the emails: NetworkLimit wrong tries within an hour (AccountConfig).
//     IPv6 /64s are cheap and one site usually holds a whole /48, so without
//     it the limit per address would multiply with every /64 an attacker
//     takes.
//
// A key's first pause lasts FirstPause. Once a pause has ended, each further
// wrong try starts the next pause, twice as long as the one before, up to
// MaxPause. ForgetAfter without a wrong try starts a key again from zero, and
// a right password does so for its pair. An account is never locked for
// good: once the pause is over, a right password works as usual.
const (
	PairThreshold    = 5
	AddressThreshold = 20
	FirstPause       = time.Minute
	MaxPause         = 15 * time.Minute
	// ForgetAfter is how long without a wrong try it takes for a key's count
	// and the length of its pauses to start again from zero. It is longer
	// than MaxPause, so the pauses can grow.
	ForgetAfter = time.Hour
)

// The default limit per email (sign-in.email-limit, sign-in.email-window).
const (
	DefaultEmailLimit  = 50
	DefaultEmailWindow = time.Hour
)

// DefaultNetworkLimit is the default of sign-in.network-limit: wrong tries
// from one IPv6 /48 within NetworkWindow before that /48 is paused. It is
// far above what people sharing one network mistype in an hour.
const (
	DefaultNetworkLimit = 200
	NetworkWindow       = time.Hour
)

// maxLevel caps the doubling, which reaches MaxPause long before.
const maxLevel = 8

// What a wrong try is counted by, also in the log (sign-in tries paused).
const (
	triesPair    = "email_and_address"
	triesAddress = "address"
	triesEmail   = "email"
	triesNetwork = "network"
	triesDevice  = "device"
)

// triesRule is when a count starts a pause: at threshold wrong tries; with a
// window, only when they fall within it (the count starts again when its
// first try is older).
type triesRule struct {
	threshold int
	window    time.Duration
}

// pausedFor is how long t still refuses tries at now, or zero.
func pausedFor(t store.Tries, now time.Time) time.Duration {
	if t.BlockedUntil == nil || !now.Before(*t.BlockedUntil) {
		return 0
	}
	return t.BlockedUntil.Sub(now)
}

// countTry counts one wrong try against t, which is not paused, before the
// password is checked, so that tries sent at the same moment cannot all slip
// in before the pause: the try that reaches the threshold starts it. A try
// that then turns out right is given back.
func countTry(t store.Tries, now time.Time, rule triesRule) store.Tries {
	if triesForgotten(t, now) {
		t = store.Tries{}
	}
	if rule.window > 0 && t.Level == 0 && t.CountingSince != nil && now.Sub(*t.CountingSince) >= rule.window {
		t.Failures, t.CountingSince = 0, nil
	}
	if t.CountingSince == nil {
		t.CountingSince = &now
	}
	t.Failures++
	t.LastFailureAt = &now
	// A pause has come and gone since the last reset: each further wrong
	// try starts the next one. Otherwise the threshold starts the first.
	if t.Level > 0 || t.Failures >= rule.threshold {
		until := now.Add(min(FirstPause<<min(t.Level, maxLevel), MaxPause))
		t.BlockedUntil = &until
		t.Level = min(t.Level+1, maxLevel)
	}
	return t
}

// triesForgotten tells whether t counts nothing any more: the next wrong try
// starts from zero.
func triesForgotten(t store.Tries, now time.Time) bool {
	return t.LastFailureAt == nil || now.Sub(*t.LastFailureAt) >= ForgetAfter
}

// giveBackTry takes back one try, counted when before became after. When
// nothing has changed since (current is still after), the count goes back to
// exactly what it was: number, time of the last wrong try and any pause the
// try started. Otherwise other tries were counted in between, and only the
// number is lowered; any pause stays.
//
// A count that started again since (CountingSince differs: its window ended,
// ForgetAfter passed, a right password cleared it) does not hold the try:
// taking it back would remove another try's count and give its sender a free
// guess. Such a count is left as it is.
func giveBackTry(current, before, after store.Tries) store.Tries {
	if sameTries(current, after) {
		return before
	}
	if !sameTime(current.CountingSince, after.CountingSince) {
		return current
	}
	current.Failures = max(0, current.Failures-1)
	return current
}

func sameTries(a, b store.Tries) bool {
	return a.Failures == b.Failures && a.Level == b.Level &&
		sameTime(a.BlockedUntil, b.BlockedUntil) && sameTime(a.LastFailureAt, b.LastFailureAt) &&
		sameTime(a.CountingSince, b.CountingSince)
}

// sameTime compares two instants as the database keeps them, to the
// microsecond.
func sameTime(a, b *time.Time) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return a.Truncate(time.Microsecond).Equal(b.Truncate(time.Microsecond))
}

// tryLimit is one of the keys a try is counted under, and its rule.
type tryLimit struct {
	key  triesKey
	rule triesRule
}

type triesKey struct{ by, value string }

// emailPlaces is how many counts tryCounter keeps for all emails.
const emailPlaces = 1 << 16

// tryCounter counts the wrong tries at a password or at the setup code, but
// for those of remembered devices, which are counted on their row. It counts
// in the memory of this process: what the server does without a
// store.LimitStore, and while that one cannot be reached.
//
// The count of an email never makes room for another: a flood would then give
// fresh guesses at a member's password. Nor does the server treat a member's
// email in any other way than an unknown one, since the difference would tell
// a stranger which emails have an account. So an email is counted at one of a
// fixed number of places, which a hash chooses. The hash is keyed with a
// secret of this process, so nobody can work out which emails share a place.
// Two that do share their count: that is rare, and accepted.
type tryCounter struct {
	mu sync.Mutex
	// counts are those of every key but the emails.
	counts *counterMemory[triesKey, store.Tries]
	emails [emailPlaces]store.Tries
	secret maphash.Seed
}

func newTryCounter(size int) *tryCounter {
	return &tryCounter{counts: newCounterMemory[triesKey](size, triesForgotten), secret: maphash.MakeSeed()}
}

// email is the place where the wrong tries at email are counted.
func (c *tryCounter) email(email string) *store.Tries {
	return &c.emails[maphash.String(c.secret, email)%emailPlaces]
}

func (c *tryCounter) get(key triesKey) store.Tries {
	if key.by == triesEmail {
		return *c.email(key.value)
	}
	t, _ := c.counts.get(key)
	return t
}

// put stores the count of key after a try.
func (c *tryCounter) put(key triesKey, t store.Tries, now time.Time) {
	if key.by == triesEmail {
		*c.email(key.value) = t
		return
	}
	c.counts.put(key, t, now)
}

// restore stores the count of key after a try was taken back.
func (c *tryCounter) restore(key triesKey, t store.Tries) {
	switch {
	case key.by == triesEmail:
		*c.email(key.value) = t
	case t == store.Tries{}:
		c.counts.drop(key)
	default:
		c.counts.set(key, t)
	}
}

// countedTry is a try that was counted, with each count before and after it.
type countedTry struct {
	counter *tryCounter
	// shared is the store the try was counted in; nil: in counter.
	shared        store.LimitStore
	limits        []tryLimit
	before, after []store.Tries
}

// count counts one try under every one of limits. When one of them is paused
// it counts nothing and returns how long that pause still lasts.
func (c *tryCounter) count(limits []tryLimit, now time.Time) (countedTry, time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	try := countedTry{counter: c, limits: limits}
	for _, l := range limits {
		t := c.get(l.key)
		if wait := pausedFor(t, now); wait > 0 {
			return countedTry{}, wait
		}
		try.before = append(try.before, t)
		try.after = append(try.after, countTry(t, now, l.rule))
	}
	for i, l := range limits {
		c.put(l.key, try.after[i], now)
	}
	return try, 0
}

// right settles a try that was right: the pair starts again from zero, and the
// try is given back to the others, where other people's wrong tries still
// count.
func (t countedTry) right(ctx context.Context) {
	if t.shared != nil {
		t.settleShared(ctx, []string{triesNetwork, triesAddress, triesEmail}, triesPair)
		return
	}
	t.giveBack(ctx, triesNetwork, triesAddress, triesEmail)
	t.counter.mu.Lock()
	defer t.counter.mu.Unlock()
	for _, l := range t.limits {
		if l.key.by == triesPair {
			t.counter.counts.drop(l.key)
		}
	}
}

// giveBack takes the try back from the counts kept by what is named.
func (t countedTry) giveBack(ctx context.Context, by ...string) {
	if t.shared != nil {
		t.settleShared(ctx, by, "")
		return
	}
	t.counter.mu.Lock()
	defer t.counter.mu.Unlock()
	for i, l := range t.limits {
		if slices.Contains(by, l.key.by) {
			t.counter.restore(l.key, giveBackTry(t.counter.get(l.key), t.before[i], t.after[i]))
		}
	}
}

// settleShared settles a try that was counted in the shared store: given back
// to the counts kept by back, and the one kept by clear cleared. When the
// store has gone meanwhile the try stays counted there, until its count is
// forgotten; the store logs that it went.
func (t countedTry) settleShared(ctx context.Context, back []string, clearBy string) {
	var settled []store.SettledTry
	for i, l := range t.limits {
		if l.key.by == clearBy || slices.Contains(back, l.key.by) {
			settled = append(settled, store.SettledTry{
				Limit: l.shared(), CountedTry: store.CountedTry{Before: t.before[i], After: t.after[i]}, Clear: l.key.by == clearBy,
			})
		}
	}
	if len(settled) > 0 {
		_ = t.shared.SettleTry(ctx, settled)
	}
}

// tryLadder is how long the pauses are, for the shared store.
var tryLadder = store.TryLadder{First: FirstPause, Max: MaxPause, ForgetAfter: ForgetAfter, MaxLevel: maxLevel}

func (l tryLimit) shared() store.TryLimit {
	t := store.TryLimit{By: l.key.by, Value: l.key.value, Threshold: l.rule.threshold, Window: l.rule.window}
	if l.key.by == triesEmail {
		t.Places = emailPlaces
	}
	return t
}

// countAnywhere counts one try in the shared store, or in memory without one
// or while it cannot be reached.
func (s *AccountService) countAnywhere(ctx context.Context, limits []tryLimit, now time.Time) (countedTry, time.Duration) {
	if s.Limits == nil {
		return s.tries.count(limits, now)
	}
	shared := make([]store.TryLimit, len(limits))
	for i, l := range limits {
		shared[i] = l.shared()
	}
	counted, wait, err := s.Limits.CountTry(ctx, now, tryLadder, shared)
	if err != nil {
		return s.tries.count(limits, now)
	}
	if wait > 0 {
		return countedTry{}, wait
	}
	try := countedTry{shared: s.Limits, limits: limits}
	for _, c := range counted {
		try.before, try.after = append(try.before, c.Before), append(try.after, c.After)
	}
	return try, 0
}

// countTry counts one try under limits. While one of them is paused it counts
// nothing and returns a *TooManyError of refusal.
func (s *AccountService) countTry(ctx context.Context, refusal string, limits []tryLimit, now time.Time) (countedTry, error) {
	try, wait := s.countAnywhere(ctx, limits, now)
	if wait > 0 {
		return countedTry{}, &TooManyError{Limit: refusal, RetryAfter: wait}
	}
	for i, l := range limits {
		if pause := pausedFor(try.after[i], now); pause > 0 {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "sign-in tries paused",
				slog.String(keyLimit, l.key.by), observability.Millis(keyPauseMS, pause))
		}
	}
	return try, nil
}

// clientTryLimits are the keys a try from client is counted under whatever it
// is a try at: its IPv6 /48, if it has one, and its address.
func (s *AccountService) clientTryLimits(client Client) []tryLimit {
	var limits []tryLimit
	if client.Network != "" {
		limits = append(limits, tryLimit{key: triesKey{triesNetwork, client.Network}, rule: triesRule{threshold: s.cfg.NetworkLimit, window: NetworkWindow}})
	}
	return append(limits, tryLimit{key: triesKey{triesAddress, client.Address}, rule: triesRule{threshold: AddressThreshold}})
}

// signInLimits are the keys a sign-in from client with email is counted
// under.
func (s *AccountService) signInLimits(client Client, email string) []tryLimit {
	return append(s.clientTryLimits(client),
		tryLimit{key: triesKey{triesPair, email + "\x00" + client.Address}, rule: triesRule{threshold: PairThreshold}},
		tryLimit{key: triesKey{triesEmail, email}, rule: triesRule{threshold: s.cfg.EmailLimit, window: s.cfg.EmailWindow}},
	)
}
