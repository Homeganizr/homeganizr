package schedule

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Changing only the interval or the end date of a repeats-after-completion
// task keeps the first due date unchecked and the open occurrence untouched.
func TestEditIntervalOrEndOnly(t *testing.T) {
	today := day("2026-12-05")
	tests := []struct {
		name    string
		old     Task
		open    *Occurrence
		updated Task
		closed  []Closed
		want    *Occurrence
	}{
		{"interval changed, first due date long past, occurrence kept",
			task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled), occ("2026-11-01"),
			task(afterDone(2, Months, "2026-11-01"), StaysUntilHandled), nil, occ("2026-11-01")},
		{"interval changed, future occurrence kept",
			task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled), occ("2026-12-12"),
			task(afterDone(3, Days, "2026-11-01"), StaysUntilHandled), nil, occ("2026-12-12")},
		{"end date added, first due date past",
			task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled), occ("2026-12-10"),
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2027-03-01"), StaysUntilHandled), nil, occ("2026-12-10")},
		{"end date removed",
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-20"), StaysUntilHandled), occ("2026-12-10"),
			task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled), nil, occ("2026-12-10")},
		{"interval and end changed together",
			task(afterDone(1, Weeks, "2026-11-01"), AutoDiscard), occ("2026-12-10"),
			task(withEnd(afterDone(2, Weeks, "2026-11-01"), "2027-01-01"), AutoDiscard), nil, occ("2026-12-10")},
		{"auto-discard occurrence whose day has passed still expires under the old rules",
			task(afterDone(1, Weeks, "2026-11-01"), AutoDiscard), occ("2026-12-01"),
			task(afterDone(1, Months, "2026-11-01"), AutoDiscard),
			[]Closed{{day("2026-12-01"), Expired, day("2026-12-01"), true}}, occ("2026-12-08")},
		{"kept occurrence falls after the new end date: it stays until handled",
			task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled), occ("2026-12-20"),
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-10"), StaysUntilHandled), nil, occ("2026-12-20")},
		{"series had ended, later end date: due on the day of the edit",
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-01"), StaysUntilHandled), nil,
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2027-01-31"), StaysUntilHandled), nil, occ("2026-12-05")},
		{"series had ended, end date removed",
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-01"), AutoDiscard), nil,
			task(afterDone(1, Weeks, "2026-11-01"), AutoDiscard), nil, occ("2026-12-05")},
		{"series had ended, new end date is today",
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-01"), AutoDiscard), nil,
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-05"), AutoDiscard), nil, occ("2026-12-05")},
		{"series ended by its last completion, only the interval changes before the end date: stays ended",
			task(withEnd(afterDone(2, Weeks, "2026-11-01"), "2026-12-10"), StaysUntilHandled), nil,
			task(withEnd(afterDone(1, Days, "2026-11-01"), "2026-12-10"), StaysUntilHandled), nil, nil},
		{"series ended, only the interval changes and the end date is today: stays ended",
			task(withEnd(afterDone(2, Weeks, "2026-11-01"), "2026-12-05"), AutoDiscard), nil,
			task(withEnd(afterDone(1, Days, "2026-11-01"), "2026-12-05"), AutoDiscard), nil, nil},
		{"series had ended, only the interval changes and the old end is still in the past: stays ended",
			task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-01"), StaysUntilHandled), nil,
			task(withEnd(afterDone(2, Weeks, "2026-11-01"), "2026-12-01"), StaysUntilHandled), nil, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := Edit(tt.old, tt.open, tt.updated, today)
			require.NoError(t, err)
			assert.Equal(t, tt.closed, got.Closed)
			assert.Equal(t, tt.want, got.Open)

			// Idempotent: saving the same edit again, from what was stored, changes nothing.
			again, err := Edit(tt.updated, got.Open, tt.updated, today)
			require.NoError(t, err)
			assert.Equal(t, Result{Open: got.Open}, again)
			twice, err := Edit(tt.old, got.Open, tt.updated, today)
			require.NoError(t, err)
			assert.Empty(t, twice.Closed)
			assert.Equal(t, got.Open, twice.Open)
		})
	}
}

func TestEditIntervalOrEndOnlyRefusals(t *testing.T) {
	today := day("2026-12-05")
	t.Run("new end date in the past, occurrence open", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)
		_, err := Edit(old, occ("2026-12-10"), task(withEnd(old.Schedule, "2026-12-04"), StaysUntilHandled), today)
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		assert.Equal(t, "afterCompletion.end", ve.Field)
	})
	t.Run("new end date in the past, nothing open", func(t *testing.T) {
		old := task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-11-20"), StaysUntilHandled)
		_, err := Edit(old, nil, task(withEnd(old.Schedule, "2026-12-04"), StaysUntilHandled), today)
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		assert.Equal(t, "afterCompletion.end", ve.Field)
	})
	t.Run("new end date before the first due date", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-12-20"), StaysUntilHandled)
		_, err := Edit(old, occ("2026-12-20"), task(withEnd(old.Schedule, "2026-12-10"), StaysUntilHandled), today)
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		assert.Equal(t, "afterCompletion.end", ve.Field)
	})
	t.Run("an invalid interval is still refused", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)
		_, err := Edit(old, occ("2026-12-10"), task(afterDone(0, Weeks, "2026-11-01"), StaysUntilHandled), today)
		require.ErrorIs(t, err, ErrInvalid)
	})
}

// A change of the first due date or of the schedule type keeps today's rules.
func TestEditFirstDueOrTypeChangeUnchanged(t *testing.T) {
	today := day("2026-12-05")
	old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)

	t.Run("first due date moved to the past is refused even with the interval", func(t *testing.T) {
		_, err := Edit(old, occ("2026-11-01"), task(afterDone(2, Weeks, "2026-11-02"), StaysUntilHandled), today)
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		assert.Equal(t, "afterCompletion.firstDue", ve.Field)
	})
	t.Run("first due date moved: occurrence superseded", func(t *testing.T) {
		got, err := Edit(old, occ("2026-11-01"), task(afterDone(2, Weeks, "2026-12-08"), StaysUntilHandled), today)
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2026-11-01"), Superseded, today, true}}, got.Closed)
		assert.Equal(t, occ("2026-12-08"), got.Open)
	})
	t.Run("type changed with a past date is refused", func(t *testing.T) {
		_, err := Edit(old, occ("2026-11-01"), task(oneOff(ScheduledDay, "2026-11-01"), StaysUntilHandled), today)
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		assert.Equal(t, "oneOff.date", ve.Field)
	})
	t.Run("type changed: occurrence superseded", func(t *testing.T) {
		got, err := Edit(old, occ("2026-11-01"), task(calInterval(1, Weeks, "2026-12-02"), StaysUntilHandled), today)
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2026-11-01"), Superseded, today, true}}, got.Closed)
		assert.Equal(t, occ("2026-12-09"), got.Open)
	})
}

func TestEditIntervalOrEndOnlyPaused(t *testing.T) {
	today := day("2026-12-05")
	old := paused(task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled))

	t.Run("interval changed, first due date past: stays paused, no occurrence", func(t *testing.T) {
		got, err := Edit(old, nil, paused(task(afterDone(2, Weeks, "2026-11-01"), StaysUntilHandled)), today)
		require.NoError(t, err)
		assert.Equal(t, Result{}, got)
	})
	t.Run("end date changed: stays paused, no occurrence", func(t *testing.T) {
		got, err := Edit(old, nil, paused(task(withEnd(old.Schedule, "2027-01-01"), StaysUntilHandled)), today)
		require.NoError(t, err)
		assert.Equal(t, Result{}, got)
	})
	t.Run("end date in the past is refused", func(t *testing.T) {
		_, err := Edit(old, nil, paused(task(withEnd(old.Schedule, "2026-12-04"), StaysUntilHandled)), today)
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		assert.Equal(t, "afterCompletion.end", ve.Field)
	})
	t.Run("a changed first due date in the past is still refused", func(t *testing.T) {
		_, err := Edit(old, nil, paused(task(afterDone(2, Weeks, "2026-11-02"), StaysUntilHandled)), today)
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		assert.Equal(t, "afterCompletion.firstDue", ve.Field)
	})
}

// Preview of an edit shows what saving would do.
func TestPreviewEdit(t *testing.T) {
	today := day("2026-12-05")
	t.Run("interval change keeps the open occurrence and uses the new interval after it", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)
		got, err := PreviewEdit(old, occ("2026-11-01"), task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled), today, 3)
		require.NoError(t, err)
		assert.Equal(t, days("2026-11-01", "2026-12-01", "2027-01-01"), got)
	})
	t.Run("series had ended: starts today", func(t *testing.T) {
		old := task(withEnd(afterDone(1, Weeks, "2026-11-01"), "2026-12-01"), StaysUntilHandled)
		got, err := PreviewEdit(old, nil, task(withEnd(old.Schedule, "2027-01-01"), StaysUntilHandled), today, 2)
		require.NoError(t, err)
		assert.Equal(t, days("2026-12-05", "2026-12-12"), got)
	})
	t.Run("end date shortens the list", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)
		got, err := PreviewEdit(old, occ("2026-12-06"), task(withEnd(old.Schedule, "2026-12-10"), StaysUntilHandled), today, 3)
		require.NoError(t, err)
		assert.Equal(t, days("2026-12-06"), got)
	})
	t.Run("refused like saving", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)
		_, err := PreviewEdit(old, occ("2026-12-06"), task(withEnd(old.Schedule, "2026-12-04"), StaysUntilHandled), today, 3)
		require.Error(t, err)
	})
	t.Run("first due date change is previewed like creation", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)
		got, err := PreviewEdit(old, occ("2026-11-01"), task(afterDone(1, Weeks, "2026-12-08"), StaysUntilHandled), today, 2)
		require.NoError(t, err)
		assert.Equal(t, days("2026-12-08", "2026-12-15"), got)
	})
	t.Run("paused: dates of a resume today, whatever the first due date", func(t *testing.T) {
		old := paused(task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled))
		got, err := PreviewEdit(old, nil, paused(task(afterDone(2, Weeks, "2026-11-01"), StaysUntilHandled)), today, 2)
		require.NoError(t, err)
		assert.Equal(t, days("2026-12-05", "2026-12-19"), got)
	})
	t.Run("unchanged schedule shows the stored occurrence", func(t *testing.T) {
		old := task(calInterval(1, Weeks, "2026-12-02"), AutoDiscard)
		got, err := PreviewEdit(old, occ("2026-12-09"), old, today, 2)
		require.NoError(t, err)
		assert.Equal(t, days("2026-12-09", "2026-12-16"), got)
	})
	t.Run("n of zero gives nothing", func(t *testing.T) {
		old := task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)
		got, err := PreviewEdit(old, occ("2026-12-06"), old, today, 0)
		require.NoError(t, err)
		assert.Nil(t, got)
	})
}
