package schedule

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestEdit(t *testing.T) {
	weekly := calInterval(1, Weeks, "2026-12-02") // Wednesdays
	type cl = Closed
	tests := []struct {
		name    string
		old     Task
		open    *Occurrence
		updated Task
		today   string
		closed  []Closed
		want    *Occurrence
	}{
		// Schedule changes: superseded, then started as if just created.
		{"calendar to another calendar rule, open in the future",
			task(weekly, AutoDiscard), occ("2026-12-09"), task(calInterval(2, Weeks, "2026-12-07"), AutoDiscard), "2026-12-05",
			[]cl{{day("2026-12-09"), Superseded, day("2026-12-05"), true}}, occ("2026-12-07")},
		{"open occurrence due today is superseded too",
			task(weekly, AutoDiscard), occ("2026-12-09"), task(calInterval(1, Days, "2026-12-01"), AutoDiscard), "2026-12-09",
			[]cl{{day("2026-12-09"), Superseded, day("2026-12-09"), true}}, occ("2026-12-09")},
		{"stale auto-discard occurrence expires first, the current one is superseded",
			task(weekly, AutoDiscard), occ("2026-12-02"), task(calInterval(2, Weeks, "2026-12-07"), AutoDiscard), "2026-12-05",
			[]cl{
				{day("2026-12-02"), Expired, day("2026-12-02"), true},
				{day("2026-12-09"), Superseded, day("2026-12-05"), false},
			}, occ("2026-12-07")},
		{"after completion still open from earlier, new interval",
			task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled), occ("2026-11-01"), task(afterDone(2, Weeks, "2026-12-06"), StaysUntilHandled), "2026-12-05",
			[]cl{{day("2026-11-01"), Superseded, day("2026-12-05"), true}}, occ("2026-12-06")},
		{"calendar with a counted-from date in the past is accepted",
			task(weekly, AutoDiscard), occ("2026-12-09"), task(calNth(1, time.Wednesday, 3, "2026-03-01"), AutoDiscard), "2026-12-05",
			[]cl{{day("2026-12-09"), Superseded, day("2026-12-05"), true}}, occ("2027-03-03")},
		{"repeating to one-off",
			task(weekly, AutoDiscard), occ("2026-12-09"), task(oneOff(Deadline, "2026-12-24"), StaysUntilHandled), "2026-12-05",
			[]cl{{day("2026-12-09"), Superseded, day("2026-12-05"), true}}, occ("2026-12-24")},
		{"undated one-off given a day",
			task(oneOff(NoDate, ""), StaysUntilHandled), &Occurrence{}, task(oneOff(ScheduledDay, "2026-12-12"), StaysUntilHandled), "2026-12-05",
			[]cl{{Date{}, Superseded, day("2026-12-05"), true}}, occ("2026-12-12")},
		{"finished one-off given a new date starts again",
			task(oneOff(ScheduledDay, "2026-11-01"), StaysUntilHandled), nil, task(oneOff(ScheduledDay, "2026-12-12"), StaysUntilHandled), "2026-12-05",
			nil, occ("2026-12-12")},
		{"series past its end date given a later end starts again",
			task(withEnd(calInterval(1, Weeks, "2026-11-04"), "2026-11-30"), AutoDiscard), nil,
			task(withEnd(calInterval(1, Weeks, "2026-11-04"), "2027-01-31"), AutoDiscard), "2026-12-05",
			nil, occ("2026-12-09")},
		{"schedule and policy both change: the new schedule runs with the new policy",
			task(weekly, StaysUntilHandled), occ("2026-12-02"), task(afterDone(1, Weeks, "2026-12-05"), AutoDiscard), "2026-12-05",
			[]cl{{day("2026-12-02"), Superseded, day("2026-12-05"), true}}, occ("2026-12-05")},

		// Miss policy only: the occurrence is kept, the new policy applies at once.
		{"stays to auto-discard: an after-completion occurrence whose day has passed expires",
			task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled), occ("2026-11-01"), task(afterDone(1, Months, "2026-11-01"), AutoDiscard), "2026-12-05",
			[]cl{
				{day("2026-11-01"), Expired, day("2026-11-01"), true},
				{day("2026-12-01"), Expired, day("2026-12-01"), false},
			}, occ("2027-01-01")},
		{"stays to auto-discard: a one-off whose day has passed expires and the task ends",
			task(oneOff(ScheduledDay, "2026-12-01"), StaysUntilHandled), occ("2026-12-01"), task(oneOff(ScheduledDay, "2026-12-01"), AutoDiscard), "2026-12-05",
			[]cl{{day("2026-12-01"), Expired, day("2026-12-01"), true}}, nil},
		{"stays to auto-discard: superseded under the old policy first, then expired",
			task(weekly, StaysUntilHandled), occ("2026-12-02"), task(weekly, AutoDiscard), "2026-12-10",
			[]cl{
				{day("2026-12-02"), Superseded, day("2026-12-09"), true},
				{day("2026-12-09"), Expired, day("2026-12-09"), false},
			}, occ("2026-12-16")},
		{"stays to auto-discard: an occurrence due today stays",
			task(weekly, StaysUntilHandled), occ("2026-12-09"), task(weekly, AutoDiscard), "2026-12-09",
			nil, occ("2026-12-09")},
		{"auto-discard to stays: a future occurrence is kept",
			task(weekly, AutoDiscard), occ("2026-12-09"), task(weekly, StaysUntilHandled), "2026-12-05",
			nil, occ("2026-12-09")},
		{"auto-discard to stays: what had already expired stays expired",
			task(weekly, AutoDiscard), occ("2026-12-02"), task(weekly, StaysUntilHandled), "2026-12-05",
			[]cl{{day("2026-12-02"), Expired, day("2026-12-02"), true}}, occ("2026-12-09")},
		{"policy change on a task whose first due date has passed is not refused",
			task(afterDone(1, Weeks, "2026-11-01"), AutoDiscard), occ("2026-12-06"), task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled), "2026-12-05",
			nil, occ("2026-12-06")},

		// Anything else: the occurrence is left alone.
		{"nothing the engine knows about changed",
			task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled), occ("2026-11-01"), task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled), "2026-12-05",
			nil, occ("2026-11-01")},
		{"one-off on a past day, edited without changing the day",
			task(oneOff(ScheduledDay, "2026-11-01"), StaysUntilHandled), occ("2026-11-01"), task(oneOff(ScheduledDay, "2026-11-01"), StaysUntilHandled), "2026-12-05",
			nil, occ("2026-11-01")},
		{"the order of chosen weekdays is not a schedule change",
			task(calWeekdays(1, "2026-11-30", time.Monday, time.Thursday), AutoDiscard), occ("2026-12-07"),
			task(calWeekdays(1, "2026-11-30", time.Thursday, time.Monday), AutoDiscard), "2026-12-05",
			nil, occ("2026-12-07")},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := Edit(tt.old, tt.open, tt.updated, day(tt.today))
			require.NoError(t, err)
			assert.Equal(t, tt.closed, got.Closed)
			assert.Equal(t, tt.want, got.Open)

			again, err := RollForward(tt.updated, got.Open, day(tt.today))
			require.NoError(t, err)
			assert.Empty(t, again.Closed, "Edit leaves a rolled-forward state")
		})
	}
}

// A schedule change follows the creation rules; an unchanged schedule is
// never checked against today.
func TestEditDates(t *testing.T) {
	today := day("2026-12-05")
	tests := []struct {
		name    string
		old     Task
		open    *Occurrence
		updated Task
		field   string
	}{
		{"new first due date in the past", task(afterDone(1, Months, "2026-12-12"), StaysUntilHandled), occ("2026-12-12"),
			task(afterDone(1, Months, "2026-12-01"), StaysUntilHandled), "afterCompletion.firstDue"},
		{"interval changed while keeping a first due date that has passed", task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled), occ("2026-11-01"),
			task(afterDone(2, Months, "2026-11-01"), StaysUntilHandled), "afterCompletion.firstDue"},
		{"one-off moved to a past day", task(oneOff(ScheduledDay, "2026-12-12"), StaysUntilHandled), occ("2026-12-12"),
			task(oneOff(ScheduledDay, "2026-12-04"), StaysUntilHandled), "oneOff.date"},
		{"calendar end date moved into the past", task(wednesdays(), AutoDiscard), occ("2026-12-09"),
			task(withEnd(wednesdays(), "2026-12-04"), AutoDiscard), "calendar.end"},
		{"paused task given a past first due date", paused(task(afterDone(1, Months, "2026-12-12"), StaysUntilHandled)), nil,
			paused(task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled)), "afterCompletion.firstDue"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			res, err := Edit(tt.old, tt.open, tt.updated, today)
			var ve *ValidationError
			require.ErrorAs(t, err, &ve)
			assert.Equal(t, tt.field, ve.Field)
			assert.Equal(t, Result{}, res)
		})
	}
}

func TestEditPaused(t *testing.T) {
	today := day("2026-12-05")
	old := paused(task(calInterval(1, Weeks, "2026-12-02"), AutoDiscard))

	t.Run("schedule change keeps the task paused with no occurrence", func(t *testing.T) {
		res, err := Edit(old, nil, paused(task(calInterval(2, Weeks, "2026-03-04"), AutoDiscard)), today)
		require.NoError(t, err)
		assert.Equal(t, Result{}, res)
	})
	t.Run("policy change", func(t *testing.T) {
		res, err := Edit(old, nil, paused(task(calInterval(1, Weeks, "2026-12-02"), StaysUntilHandled)), today)
		require.NoError(t, err)
		assert.Equal(t, Result{}, res)
	})
	t.Run("an unchanged schedule with a past first due date is not checked", func(t *testing.T) {
		ac := paused(task(afterDone(1, Weeks, "2026-01-01"), StaysUntilHandled))
		_, err := Edit(ac, nil, ac, today)
		require.NoError(t, err)
	})
	t.Run("a paused task has no open occurrence", func(t *testing.T) {
		_, err := Edit(old, occ("2026-12-09"), old, today)
		require.ErrorIs(t, err, ErrPaused)
	})
	t.Run("pausing is not an edit", func(t *testing.T) {
		active := task(calInterval(1, Weeks, "2026-12-02"), AutoDiscard)
		_, err := Edit(active, occ("2026-12-09"), old, today)
		require.ErrorIs(t, err, ErrInvalidTransition)
		_, err = Edit(old, nil, active, today)
		require.ErrorIs(t, err, ErrInvalidTransition)
	})
	t.Run("a one-off cannot become paused through an edit", func(t *testing.T) {
		_, err := Edit(old, nil, paused(task(oneOff(NoDate, ""), StaysUntilHandled)), today)
		require.ErrorIs(t, err, ErrInvalid)
	})
}

func TestScheduleEqual(t *testing.T) {
	base := calNth(1, time.Monday, 1, "2026-12-01")
	other := calNth(1, time.Monday, 1, "2026-12-01")
	assert.True(t, base.Equal(other), "distinct Weekday pointers with the same value")
	other.Calendar.Weekday = ptr(time.Tuesday)
	assert.False(t, base.Equal(other))
	other.Calendar.Weekday = nil
	assert.False(t, base.Equal(other))

	assert.True(t, calWeekdays(1, "2026-12-01", time.Monday, time.Sunday).Equal(calWeekdays(1, "2026-12-01", time.Sunday, time.Monday)))
	assert.False(t, calWeekdays(1, "2026-12-01", time.Monday).Equal(calWeekdays(1, "2026-12-01", time.Monday, time.Sunday)))
	assert.False(t, calWeekdays(1, "2026-12-01", time.Monday).Equal(calWeekdays(2, "2026-12-01", time.Monday)))
	assert.False(t, withEnd(base, "2027-12-01").Equal(base))
	assert.False(t, afterDone(1, Weeks, "2026-12-01").Equal(afterDone(1, Days, "2026-12-01")))
	assert.False(t, oneOff(ScheduledDay, "2026-12-01").Equal(oneOff(Deadline, "2026-12-01")))
	assert.True(t, oneOff(NoDate, "").Equal(oneOff(NoDate, "")))
}

func wednesdays() Schedule { return calInterval(1, Weeks, "2026-12-02") }
