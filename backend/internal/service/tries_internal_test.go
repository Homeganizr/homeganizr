package service

import (
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

var t0 = time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)

var pairRule = triesRule{threshold: PairThreshold}

// wrongTries counts n wrong tries, one second apart, from at.
func wrongTries(count store.Tries, at time.Time, n int, rule triesRule) (store.Tries, time.Time) {
	for range n {
		count = countTry(count, at, rule)
		at = at.Add(time.Second)
	}
	return count, at
}

func TestThePauseStartsAtTheThreshold(t *testing.T) {
	count, at := wrongTries(store.Tries{}, t0, PairThreshold-1, pairRule)
	assert.Zero(t, pausedFor(count, at), "four wrong tries: no pause")
	count = countTry(count, at, pairRule)
	assert.Equal(t, FirstPause, pausedFor(count, at), "the fifth starts a one-minute pause")
	assert.Equal(t, 30*time.Second, pausedFor(count, at.Add(30*time.Second)))
	assert.Zero(t, pausedFor(count, at.Add(FirstPause)), "over after a minute")
}

// Once a pause has ended, each further wrong try starts the next pause,
// twice as long, up to fifteen minutes (docs/product.md: "doubling with each
// further wrong try up to 15").
func TestEachWrongTryAfterAPauseStartsTheNextOne(t *testing.T) {
	count, at := wrongTries(store.Tries{}, t0, PairThreshold, pairRule)
	pauses := []time.Duration{pausedFor(count, at.Add(-time.Second))}
	for range 6 {
		at = *count.BlockedUntil
		count = countTry(count, at, pairRule)
		pauses = append(pauses, pausedFor(count, at))
	}
	assert.Equal(t, []time.Duration{time.Minute, 2 * time.Minute, 4 * time.Minute, 8 * time.Minute, MaxPause, MaxPause, MaxPause}, pauses)
}

func TestWrongTriesAreForgottenAfterAnHour(t *testing.T) {
	count, at := wrongTries(store.Tries{}, t0, PairThreshold, pairRule)
	require.NotZero(t, count.Level)
	count, at = wrongTries(count, at.Add(ForgetAfter), PairThreshold-1, pairRule)
	assert.Zero(t, pausedFor(count, at), "the count started again")
	count = countTry(count, at, pairRule)
	assert.Equal(t, FirstPause, pausedFor(count, at), "the pauses start again from a minute")
}

// The limit per email counts wrong tries within its window: older ones no
// longer count, even without an hour's quiet.
func TestTheEmailLimitCountsWithinItsWindow(t *testing.T) {
	rule := triesRule{threshold: 50, window: time.Hour}
	at := t0
	var count store.Tries
	for range 49 {
		count = countTry(count, at, rule)
		at = at.Add(70 * time.Second) // 49 tries over 57 minutes
	}
	require.Zero(t, pausedFor(count, at))
	at = t0.Add(59 * time.Minute)
	count = countTry(count, at, rule)
	assert.Equal(t, FirstPause, pausedFor(count, at), "the fiftieth within the hour pauses the email")

	count = store.Tries{}
	at = t0
	for range 49 {
		count = countTry(count, at, rule)
		at = at.Add(74 * time.Second) // 49 tries over 60 minutes, never an hour's quiet
	}
	count = countTry(count, at, rule)
	assert.Zero(t, pausedFor(count, at), "the first tries are out of the window: the count started again")
	assert.Equal(t, 1, count.Failures)
}

// A right try on an address or an email is given back whole when nothing
// else was counted meanwhile: its time too, so it does not keep the count
// alive, and any pause it started.
func TestARightTryIsGivenBack(t *testing.T) {
	rule := triesRule{threshold: AddressThreshold}
	before, at := wrongTries(store.Tries{}, t0, AddressThreshold-1, rule)
	after := countTry(before, at, rule)
	require.NotZero(t, pausedFor(after, at), "the right try, counted before its check, started a pause")

	restored := giveBackTry(after, before, after)
	assert.Equal(t, before, restored)
	assert.Zero(t, pausedFor(restored, at))
	assert.Equal(t, t0.Add(time.Duration(AddressThreshold-2)*time.Second), *restored.LastFailureAt, "the last wrong try is the last one counted before")

	// The same state read back from the database, to the microsecond.
	roundTrip := after
	until := after.BlockedUntil.Add(400 * time.Nanosecond)
	roundTrip.BlockedUntil = &until
	assert.Equal(t, before, giveBackTry(roundTrip, before, after))

	// Someone else's wrong try was counted meanwhile: only the count goes
	// down.
	other := countTry(after, at.Add(time.Second), rule)
	given := giveBackTry(other, before, after)
	assert.Equal(t, other.Failures-1, given.Failures)
	assert.Equal(t, other.LastFailureAt, given.LastFailureAt)
	assert.Zero(t, giveBackTry(store.Tries{}, before, after).Failures)
}

// A give-back lowers a count only while the count still holds the try that is
// taken back. A count that started again since (its window ended, a right
// password cleared it, or it was dropped to make room) holds other
// tries only, and is left as it is.
func TestAGiveBackLeavesACountThatStartedAgain(t *testing.T) {
	rule := triesRule{threshold: 10, window: time.Hour}
	before, at := wrongTries(store.Tries{}, t0, 5, rule)
	after := countTry(before, at, rule)

	// The window ended, and another try started the count again.
	later := at.Add(time.Hour)
	restarted := countTry(after, later, rule)
	require.Equal(t, 1, restarted.Failures)
	assert.Equal(t, restarted, giveBackTry(restarted, before, after), "a new window")

	// The count was dropped, and started again by another try.
	recreated := countTry(store.Tries{}, at.Add(time.Second), rule)
	assert.Equal(t, recreated, giveBackTry(recreated, before, after), "a new count")

	// A right password cleared the count, then another try counted.
	cleared := countTry(store.Tries{}, at.Add(time.Second), rule)
	assert.Equal(t, cleared, giveBackTry(cleared, before, after), "after a right password")
	assert.Equal(t, store.Tries{}, giveBackTry(store.Tries{}, before, after), "a cleared count")
}

// Giving back never brings a count below zero, and never lifts a pause that
// other tries earned.
func TestAGiveBackKeepsTheCountAboveZeroAndThePause(t *testing.T) {
	rule := triesRule{threshold: 3, window: time.Hour}
	before, at := wrongTries(store.Tries{}, t0, 1, rule)
	after := countTry(before, at, rule)

	// The same window, and the count is already lower than it was.
	low := after
	low.Failures = 0
	assert.Zero(t, giveBackTry(low, before, after).Failures)

	// Others counted in between and earned a pause: the count goes down, the
	// pause stays.
	other, at := wrongTries(after, at.Add(time.Second), 2, rule)
	require.NotZero(t, pausedFor(other, at), "the others' tries started a pause")
	given := giveBackTry(other, before, after)
	assert.Equal(t, other.Failures-1, given.Failures)
	assert.Equal(t, other.BlockedUntil, given.BlockedUntil)
	assert.Equal(t, other.Level, given.Level)
}

func addressLimit(address string) tryLimit {
	return tryLimit{key: triesKey{triesAddress, address}, rule: triesRule{threshold: 5}}
}

func emailLimit(email string) tryLimit {
	return tryLimit{key: triesKey{triesEmail, email}, rule: triesRule{threshold: 5}}
}

// Tries sent together are counted before any is judged, so that no more than
// the threshold get through.
func TestTriesSentTogetherNeverExceedTheThreshold(t *testing.T) {
	c := newTryCounter(10)
	var counted atomic.Int32
	var wg sync.WaitGroup
	for range 100 {
		wg.Go(func() {
			if _, wait := c.count([]tryLimit{addressLimit("a"), emailLimit("ada@example.com")}, t0); wait == 0 {
				counted.Add(1)
			}
		})
	}
	wg.Wait()
	assert.Equal(t, int32(5), counted.Load())
}

// While one of a try's keys is paused, it counts under none of them.
func TestATryRefusedByAPauseCountsNowhere(t *testing.T) {
	c := newTryCounter(10)
	for range 5 {
		c.count([]tryLimit{addressLimit("a")}, t0)
	}
	_, wait := c.count([]tryLimit{addressLimit("b"), addressLimit("a")}, t0.Add(20*time.Second))
	assert.Equal(t, 40*time.Second, wait)
	assert.Len(t, c.counts.counters, 1)
}

// However many addresses and emails a flood brings, an email stays paused, and
// the flood takes no more room than the memory has. A member's email and an
// unknown one answer alike, or the flood would tell which emails have an
// account.
func TestAFloodDoesNotChangeHowAPausedEmailAnswers(t *testing.T) {
	u := newUncheckedStack(t, map[string]bool{"ada@example.com": true})
	u.s.tries = newTryCounter(20)
	next := 0
	signIn := func(email string) error { // each time from another address
		next++
		_, err := u.s.SignIn(t.Context(), email, "wrong guess", Client{Address: strconv.Itoa(next)})
		return err
	}
	for _, email := range []string{"ada@example.com", "nobody@example.com"} {
		t.Run(email, func(t *testing.T) {
			for range u.s.cfg.EmailLimit {
				require.ErrorIs(t, signIn(email), ErrInvalidCredentials)
			}
			for i := range 100 {
				require.ErrorIs(t, signIn("flood"+strconv.Itoa(i)+"@example.com"), ErrInvalidCredentials)
			}
			assert.Equal(t, FirstPause, retryAfter(t, signIn(email)))
			assert.Len(t, u.s.tries.counts.counters, 20)
			u.advance(time.Hour)
		})
	}
}

// A right password starts the pair again from zero, and takes its own try
// alone back from the other counts.
func TestARightTryClearsThePairOnly(t *testing.T) {
	c := newTryCounter(10)
	pair := tryLimit{key: triesKey{triesPair, "p"}, rule: pairRule}
	limits := []tryLimit{addressLimit("a"), pair}
	c.count(limits, t0)
	c.count(limits, t0)
	try, wait := c.count(limits, t0.Add(time.Second))
	require.Zero(t, wait)
	try.right(t.Context())
	address, _ := c.counts.get(triesKey{triesAddress, "a"})
	assert.Equal(t, 2, address.Failures)
	assert.Equal(t, t0, *address.LastFailureAt)
	assert.Len(t, c.counts.counters, 1, "the pair's count is gone")

	// Dropped to make room meanwhile, there is nothing to give back.
	try, _ = c.count(limits, t0)
	c.counts.drop(triesKey{triesAddress, "a"})
	try.right(t.Context())
	assert.Empty(t, c.counts.counters)
}
