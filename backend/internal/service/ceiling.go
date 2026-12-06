package service

import (
	"context"
	"log/slog"
	"sync"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// The ceiling on the counter tables (counters.max-rows). Every counted wrong
// sign-in try and every household creation may add rows to
// sign_in_throttles or rate_limits, and the limits per address bound how
// many each network adds, not how many networks there are. The ceiling
// bounds the tables as a whole: once one holds MaxCounterRows rows, a request
// that would need a new row in it is refused with the usual wait answer,
// before any password is checked, and a request whose rows all exist goes on
// as usual. It fails closed: a try that cannot be counted is not let
// through. The sweep deletes old rows, and the refusals stop once a count
// finds the table under the ceiling again; so a refusal announces the time
// left until the next sweep (retryAfter).
//
// The rows are counted by the database at most once per ceilingRecount, and
// between two counts each row this instance creates is added to the last
// count; so on one instance the ceiling is exact, and with several each may
// add, between two counts, the rows the others created unseen.

// DefaultMaxCounterRows is the default ceiling per table. A row with its
// index entries takes about 200 bytes, so a full table is about 200 MB. A
// self-hosted household writes a handful of rows a day, and a deployment of
// a hundred thousand households, each mistyping a password a few times a
// day, keeps far fewer than a million rows within the hour a row lives.
const DefaultMaxCounterRows = 1_000_000

// ceilingRecount is how often the tables are counted again.
const ceilingRecount = 10 * time.Second

// The counter tables, as the ceiling's log names them.
const (
	tableThrottles  = "sign_in_throttles"
	tableRateLimits = "rate_limits"
)

// Log keys of the ceiling's line.
const (
	keyTable   = "table"
	keyRows    = "rows"
	keyMaxRows = "max_rows"
)

// counterCeiling tracks how full each counter table is.
type counterCeiling struct {
	max int64
	// interval is the sweep's: how often, at most, the ceiling being reached
	// is logged (the time it takes for things to change), and the longest a
	// refusal waits for the next sweep.
	interval time.Duration
	mu       sync.Mutex
	tables   map[string]*tableRows
	// sweptAt is when the last sweep started (sweptOnce: there was one).
	sweptAt   time.Time
	sweptOnce bool
}

type tableRows struct {
	rows      int64
	known     bool
	counting  bool
	countedAt time.Time
	warnedAt  time.Time
	warned    bool
}

func newCounterCeiling(maxRows int64, sweepInterval time.Duration) *counterCeiling {
	return &counterCeiling{
		max: maxRows, interval: sweepInterval,
		tables: map[string]*tableRows{tableThrottles: {}, tableRateLimits: {}},
	}
}

// reached reports whether table holds the ceiling's number of rows or more,
// counting it with count when the last count is older than ceilingRecount.
// Only one caller counts at a time; the others use the last count meanwhile.
// It logs a Warn, at most once per warnEvery, while the ceiling is reached.
func (c *counterCeiling) reached(ctx context.Context, table string, now time.Time, count func(ctx context.Context) (int64, error)) (bool, error) {
	if c.max <= 0 {
		return false, nil
	}
	c.mu.Lock()
	t := c.tables[table]
	if (!t.known || now.Sub(t.countedAt) >= ceilingRecount) && !t.counting {
		t.counting = true
		c.mu.Unlock()
		n, err := count(ctx)
		c.mu.Lock()
		t.counting = false
		if err != nil {
			c.mu.Unlock()
			return false, err
		}
		t.rows, t.known, t.countedAt = n, true, now
	}
	// While another caller recounts, the last count (0 before the first)
	// stands.
	full := t.rows >= c.max
	warn := full && (!t.warned || now.Sub(t.warnedAt) >= c.interval)
	if warn {
		t.warned, t.warnedAt = true, now
	}
	rows := t.rows
	c.mu.Unlock()
	if warn {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "counter table full: requests that need a new row are refused",
			slog.String(keyTable, table), slog.Int64(keyRows, rows), slog.Int64(keyMaxRows, c.max))
	}
	return full, nil
}

// added records n rows this instance created in table since its last count.
func (c *counterCeiling) added(table string, n int64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.tables[table].rows += n
}

// swept records that a sweep started at now: the next is due one interval
// later.
func (c *counterCeiling) swept(now time.Time) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.sweptAt, c.sweptOnce = now, true
}

// retryAfter is the wait a refusal at the ceiling announces: the time left
// until the next sweep, which may free rows, at least a second and at most
// the sweep's interval (also before the first sweep, and when the next one
// is late).
func (c *counterCeiling) retryAfter(now time.Time) time.Duration {
	c.mu.Lock()
	defer c.mu.Unlock()
	if !c.sweptOnce {
		return max(c.interval, time.Second)
	}
	return min(max(c.sweptAt.Add(c.interval).Sub(now), time.Second), max(c.interval, time.Second))
}

// forget makes the next check count every table again: the sweep has just
// deleted rows. Until that count, the last one stands.
func (c *counterCeiling) forget() {
	c.mu.Lock()
	defer c.mu.Unlock()
	for _, t := range c.tables {
		t.known = false
	}
}
