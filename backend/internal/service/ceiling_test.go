package service

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// The ceiling counts each table at most once per ceilingRecount, adds what
// this instance creates in between, warns once per interval while full, and
// counts again after a sweep.
func TestTheCounterCeiling(t *testing.T) {
	logger, rec := logtest.New(t)
	ctx := observability.WithLogger(t.Context(), logger)
	c := newCounterCeiling(3, time.Hour)
	stored, counts := int64(1), 0
	count := func(context.Context) (int64, error) { counts++; return stored, nil }
	at := time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)

	full, err := c.reached(ctx, tableThrottles, at, count)
	require.NoError(t, err)
	assert.False(t, full)
	c.added(tableThrottles, 2)
	stored = 3
	full, err = c.reached(ctx, tableThrottles, at.Add(time.Second), count)
	require.NoError(t, err)
	assert.True(t, full, "what this instance added counts before the next count")
	assert.Equal(t, 1, counts, "counted once within ceilingRecount")
	full, err = c.reached(ctx, tableRateLimits, at, count)
	require.NoError(t, err)
	assert.True(t, full, "each table is counted on its own")
	stored = 1
	full, err = c.reached(ctx, tableRateLimits, at.Add(time.Minute), count)
	require.NoError(t, err)
	assert.False(t, full)

	full, _ = c.reached(ctx, tableThrottles, at.Add(2*time.Second), count)
	assert.True(t, full)
	assert.Len(t, rec.Find("counter table full: requests that need a new row are refused"), 2, "once per table within the interval")

	c.forget()
	full, err = c.reached(ctx, tableThrottles, at.Add(3*time.Second), count)
	require.NoError(t, err)
	assert.False(t, full, "after a sweep the table is counted again")

	stored = 5
	_, _ = c.reached(ctx, tableThrottles, at.Add(2*time.Hour), count)
	line := rec.Find("counter table full: requests that need a new row are refused")
	require.Len(t, line, 3, "warned again once the interval has passed")
	assert.Equal(t, "WARN", line[2].Level)
	assert.Equal(t, "sign_in_throttles", line[2].Str("table"))

	none := newCounterCeiling(0, time.Hour)
	full, err = none.reached(ctx, tableThrottles, at, func(context.Context) (int64, error) { t.Fatal("not counted"); return 0, nil })
	require.NoError(t, err)
	assert.False(t, full, "no ceiling configured")
}

// A refusal at the ceiling announces the time left until the next sweep, at
// least a second and at most the sweep's interval.
func TestTheCeilingAnnouncesTheNextSweep(t *testing.T) {
	c := newCounterCeiling(3, time.Hour)
	at := time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)
	assert.Equal(t, time.Hour, c.retryAfter(at), "before the first sweep: one interval")
	c.swept(at)
	assert.Equal(t, time.Hour, c.retryAfter(at))
	assert.Equal(t, 45*time.Minute, c.retryAfter(at.Add(15*time.Minute)))
	assert.Equal(t, time.Second, c.retryAfter(at.Add(time.Hour)), "the sweep is due: never zero")
	assert.Equal(t, time.Second, c.retryAfter(at.Add(3*time.Hour)), "the sweep is late")
	assert.Equal(t, time.Hour, c.retryAfter(at.Add(-time.Minute)), "a clock that went back: never more than the interval")
}

// A Warn a flood repeats is written once per interval for each kind, and
// says how many occurrences it stands for.
func TestTheWarnLimiter(t *testing.T) {
	w := newWarnLimiter(time.Minute)
	at := time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)
	assert.Equal(t, 1, w.note("a", at), "the first is written")
	assert.Equal(t, 0, w.note("a", at.Add(time.Second)))
	assert.Equal(t, 0, w.note("a", at.Add(59*time.Second)))
	assert.Equal(t, 1, w.note("b", at.Add(time.Second)), "each kind on its own")
	assert.Equal(t, 3, w.note("a", at.Add(time.Minute)), "the two held back and this one")
	assert.Equal(t, 0, w.note("a", at.Add(time.Minute+time.Second)))
}
