package schedule

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCreate(t *testing.T) {
	tests := []struct {
		name  string
		s     Schedule
		today string
		want  *Occurrence
	}{
		{"one-off on a day", oneOff(ScheduledDay, "2026-12-12"), "2026-12-05", occ("2026-12-12")},
		{"one-off on today", oneOff(ScheduledDay, "2026-12-05"), "2026-12-05", occ("2026-12-05")},
		{"one-off by a deadline", oneOff(Deadline, "2027-03-14"), "2026-12-05", occ("2027-03-14")},
		{"one-off with no date", oneOff(NoDate, ""), "2026-12-05", &Occurrence{}},
		{"after completion, first due in the future", afterDone(1, Months, "2026-12-12"), "2026-12-05", occ("2026-12-12")},
		{"after completion, first due today", afterDone(1, Months, "2026-12-05"), "2026-12-05", occ("2026-12-05")},
		{"calendar, counted-from in the past starts from today", calNth(1, time.Wednesday, 3, "2026-03-01"), "2026-12-02", occ("2026-12-02")},
		{"calendar, counted-from in the past, next match", calNth(1, time.Wednesday, 3, "2026-03-01"), "2026-12-03", occ("2027-03-03")},
		{"calendar, counted-from years ago", calInterval(1, Weeks, "2020-01-01"), "2026-12-05", occ("2026-12-09")},
		{"calendar, counted-from in the future", calWeekdays(1, "2027-01-01", time.Monday), "2026-12-05", occ("2027-01-04")},
		{"calendar, end date on the first match", withEnd(calDayOfMonth(15, 1, "2027-01-01"), "2027-01-15"), "2026-12-05", occ("2027-01-15")},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			for _, p := range []MissPolicy{AutoDiscard, StaysUntilHandled} {
				got, err := Create(task(tt.s, p), day(tt.today))
				require.NoError(t, err)
				assert.Empty(t, got.Closed)
				assert.Equal(t, tt.want, got.Open)
			}
		})
	}
}

// "No dates in the past when creating" (product.md, Scheduling details).
func TestCreateRefusesPastDates(t *testing.T) {
	today := day("2026-12-05")
	tests := []struct {
		name  string
		task  Task
		field string
	}{
		{"one-off scheduled day yesterday", task(oneOff(ScheduledDay, "2026-12-04"), StaysUntilHandled), "oneOff.date"},
		{"one-off deadline last month", task(oneOff(Deadline, "2026-11-01"), AutoDiscard), "oneOff.date"},
		{"after completion first due yesterday", task(afterDone(1, Weeks, "2026-12-04"), StaysUntilHandled), "afterCompletion.firstDue"},
		{"after completion first due long ago, auto-discard", task(afterDone(1, Weeks, "2026-10-01"), AutoDiscard), "afterCompletion.firstDue"},
		{"calendar end date in the past", task(withEnd(calInterval(1, Weeks, "2026-01-07"), "2026-12-01"), AutoDiscard), "calendar.end"},
		{"calendar with no date between today and its end", task(withEnd(calInterval(1, Years, "2026-06-01"), "2026-12-31"), AutoDiscard), "calendar.end"},
		{"a new task cannot be paused", paused(task(calInterval(1, Weeks, "2026-12-09"), AutoDiscard)), "paused"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := Create(tt.task, today)
			require.ErrorIs(t, err, ErrInvalid)
			var ve *ValidationError
			require.ErrorAs(t, err, &ve)
			assert.Equal(t, tt.field, ve.Field)
			// The rule needs today, so Validate alone accepts the schedule.
			if tt.field != "paused" {
				assert.NoError(t, tt.task.Validate())
			}
		})
	}
	t.Run("invalid today", func(t *testing.T) {
		_, err := Create(task(oneOff(NoDate, ""), StaysUntilHandled), Date{})
		require.ErrorIs(t, err, ErrInvalidDate)
	})
}

func TestNextAfter(t *testing.T) {
	monthly := afterDone(1, Months, "2026-12-01")
	weekly := calInterval(1, Weeks, "2026-12-02") // Wednesdays
	tests := []struct {
		name string
		s    Schedule
		prev string
		how  State
		on   string
		want *Occurrence
	}{
		{"one-off done", oneOff(ScheduledDay, "2026-12-12"), "2026-12-12", Done, "2026-12-12", nil},
		{"one-off expired", oneOff(Deadline, "2026-12-12"), "2026-12-12", Expired, "2026-12-12", nil},
		{"undated one-off done", oneOff(NoDate, ""), "", Done, "2026-12-12", nil},

		{"after completion, done on the day", monthly, "2026-12-01", Done, "2026-12-01", occ("2027-01-01")},
		{"after completion, done late", monthly, "2026-12-01", Done, "2026-12-05", occ("2027-01-05")},
		{"after completion, done early", monthly, "2026-12-01", Done, "2026-11-25", occ("2026-12-25")},
		{"after completion, discarded by hand", monthly, "2026-12-01", Discarded, "2026-12-09", occ("2027-01-09")},
		{"after completion, expired counts from the missed date", monthly, "2026-12-01", Expired, "2026-12-02", occ("2027-01-01")},
		{"after completion, done on the 31st", afterDone(1, Months, "2027-01-31"), "2027-01-31", Done, "2027-01-31", occ("2027-02-28")},
		{"after completion, 29 February yearly", afterDone(1, Years, "2028-02-29"), "2028-02-29", Done, "2028-02-29", occ("2029-02-28")},
		{"after completion, next after end date", withEnd(monthly, "2026-12-31"), "2026-12-01", Done, "2026-12-01", nil},
		{"after completion, next on end date", withEnd(monthly, "2027-01-01"), "2026-12-01", Done, "2026-12-01", occ("2027-01-01")},

		{"calendar, done on the day", weekly, "2026-12-09", Done, "2026-12-09", occ("2026-12-16")},
		{"calendar, done early keeps the calendar", weekly, "2026-12-09", Done, "2026-12-05", occ("2026-12-16")},
		{"calendar, done late keeps the calendar", weekly, "2026-12-09", Done, "2026-12-11", occ("2026-12-16")},
		{"calendar, discarded", weekly, "2026-12-09", Discarded, "2026-12-03", occ("2026-12-16")},
		{"calendar, expired", weekly, "2026-12-09", Expired, "2026-12-09", occ("2026-12-16")},
		{"calendar, end date before the next", withEnd(weekly, "2026-12-15"), "2026-12-09", Done, "2026-12-09", nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, nextAfter(tt.s, day(tt.prev), tt.how, day(tt.on)))
		})
	}
}

func TestRollForward(t *testing.T) {
	weekly := calInterval(1, Weeks, "2026-12-02") // Wednesdays
	type cl = Closed
	tests := []struct {
		name   string
		task   Task
		open   *Occurrence
		today  string
		closed []Closed
		want   *Occurrence
	}{
		// One-off.
		{"one-off on a day, auto-discard, on its day", task(oneOff(ScheduledDay, "2026-12-05"), AutoDiscard), occ("2026-12-05"), "2026-12-05",
			nil, occ("2026-12-05")},
		{"one-off on a day, auto-discard, day after", task(oneOff(ScheduledDay, "2026-12-05"), AutoDiscard), occ("2026-12-05"), "2026-12-06",
			[]cl{{day("2026-12-05"), Expired, day("2026-12-05"), true}}, nil},
		{"one-off deadline, auto-discard, after deadline", task(oneOff(Deadline, "2026-12-05"), AutoDiscard), occ("2026-12-05"), "2027-02-01",
			[]cl{{day("2026-12-05"), Expired, day("2026-12-05"), true}}, nil},
		{"one-off no date, auto-discard, never expires", task(oneOff(NoDate, ""), AutoDiscard), &Occurrence{}, "2030-01-01",
			nil, &Occurrence{}},
		{"one-off on a day, stays until handled", task(oneOff(ScheduledDay, "2026-12-05"), StaysUntilHandled), occ("2026-12-05"), "2027-06-01",
			nil, occ("2026-12-05")},
		{"one-off deadline, stays until handled", task(oneOff(Deadline, "2026-12-05"), StaysUntilHandled), occ("2026-12-05"), "2027-06-01",
			nil, occ("2026-12-05")},

		// After completion.
		{"after completion, auto-discard, missed: one interval after the missed date", task(afterDone(1, Weeks, "2026-12-01"), AutoDiscard), occ("2026-12-01"), "2026-12-05",
			[]cl{{day("2026-12-01"), Expired, day("2026-12-01"), true}}, occ("2026-12-08")},
		{"after completion, auto-discard, several missed", task(afterDone(1, Weeks, "2026-11-01"), AutoDiscard), occ("2026-11-01"), "2026-12-05",
			[]cl{
				{day("2026-11-01"), Expired, day("2026-11-01"), true},
				{day("2026-11-08"), Expired, day("2026-11-08"), false},
				{day("2026-11-15"), Expired, day("2026-11-15"), false},
				{day("2026-11-22"), Expired, day("2026-11-22"), false},
				{day("2026-11-29"), Expired, day("2026-11-29"), false},
			}, occ("2026-12-06")},
		{"after completion, auto-discard, monthly chain from the 31st", task(afterDone(1, Months, "2027-01-31"), AutoDiscard), occ("2027-01-31"), "2027-04-15",
			[]cl{
				{day("2027-01-31"), Expired, day("2027-01-31"), true},
				{day("2027-02-28"), Expired, day("2027-02-28"), false},
				{day("2027-03-28"), Expired, day("2027-03-28"), false},
			}, occ("2027-04-28")},
		{"after completion, auto-discard, next lands on today", task(afterDone(4, Days, "2026-12-01"), AutoDiscard), occ("2026-12-01"), "2026-12-05",
			[]cl{{day("2026-12-01"), Expired, day("2026-12-01"), true}}, occ("2026-12-05")},
		{"after completion, auto-discard, end date before the next", task(withEnd(afterDone(1, Weeks, "2026-12-01"), "2026-12-07"), AutoDiscard), occ("2026-12-01"), "2026-12-10",
			[]cl{{day("2026-12-01"), Expired, day("2026-12-01"), true}}, nil},
		{"after completion, auto-discard, not yet due", task(afterDone(1, Weeks, "2026-12-08"), AutoDiscard), occ("2026-12-08"), "2026-12-05",
			nil, occ("2026-12-08")},
		{"after completion, stays until handled, long past", task(afterDone(1, Weeks, "2026-01-01"), StaysUntilHandled), occ("2026-01-01"), "2026-12-05",
			nil, occ("2026-01-01")},

		// Calendar, auto-discard.
		{"calendar, auto-discard, on its day", task(weekly, AutoDiscard), occ("2026-12-02"), "2026-12-02",
			nil, occ("2026-12-02")},
		{"calendar, auto-discard, expires at the end of its day", task(weekly, AutoDiscard), occ("2026-12-02"), "2026-12-03",
			[]cl{{day("2026-12-02"), Expired, day("2026-12-02"), true}}, occ("2026-12-09")},
		{"calendar, auto-discard, next arrives today", task(weekly, AutoDiscard), occ("2026-12-02"), "2026-12-09",
			[]cl{{day("2026-12-02"), Expired, day("2026-12-02"), true}}, occ("2026-12-09")},
		{"calendar, auto-discard, gap of three weeks", task(weekly, AutoDiscard), occ("2026-12-02"), "2026-12-24",
			[]cl{
				{day("2026-12-02"), Expired, day("2026-12-02"), true},
				{day("2026-12-09"), Expired, day("2026-12-09"), false},
				{day("2026-12-16"), Expired, day("2026-12-16"), false},
				{day("2026-12-23"), Expired, day("2026-12-23"), false},
			}, occ("2026-12-30")},
		{"calendar, auto-discard, end date before the next", task(withEnd(weekly, "2026-12-08"), AutoDiscard), occ("2026-12-02"), "2026-12-10",
			[]cl{{day("2026-12-02"), Expired, day("2026-12-02"), true}}, nil},
		{"calendar, auto-discard, monthly on the 31st", task(calDayOfMonth(31, 1, "2027-01-01"), AutoDiscard), occ("2027-01-31"), "2027-03-01",
			[]cl{
				{day("2027-01-31"), Expired, day("2027-01-31"), true},
				{day("2027-02-28"), Expired, day("2027-02-28"), false},
			}, occ("2027-03-31")},
		{"calendar, auto-discard, completed early so open is in the future", task(weekly, AutoDiscard), occ("2026-12-16"), "2026-12-10",
			nil, occ("2026-12-16")},

		// Calendar, stays until handled.
		{"calendar, stays, next not arrived", task(weekly, StaysUntilHandled), occ("2026-12-02"), "2026-12-08",
			nil, occ("2026-12-02")},
		{"calendar, stays, next arrives: older closed silently", task(weekly, StaysUntilHandled), occ("2026-12-02"), "2026-12-09",
			[]cl{{day("2026-12-02"), Superseded, day("2026-12-09"), true}}, occ("2026-12-09")},
		{"calendar, stays, two newer arrived", task(weekly, StaysUntilHandled), occ("2026-12-02"), "2026-12-20",
			[]cl{
				{day("2026-12-02"), Superseded, day("2026-12-09"), true},
				{day("2026-12-09"), Superseded, day("2026-12-16"), false},
			}, occ("2026-12-16")},
		{"calendar, stays, end date stops superseding", task(withEnd(weekly, "2026-12-12"), StaysUntilHandled), occ("2026-12-02"), "2026-12-30",
			[]cl{{day("2026-12-02"), Superseded, day("2026-12-09"), true}}, occ("2026-12-09")},
		{"calendar, stays, last occurrence before end stays open", task(withEnd(weekly, "2026-12-12"), StaysUntilHandled), occ("2026-12-09"), "2027-06-01",
			nil, occ("2026-12-09")},
		{"calendar, stays, Nth weekday across the new year", task(calNth(Last, time.Friday, 1, "2026-12-01"), StaysUntilHandled), occ("2026-12-25"), "2027-02-01",
			[]cl{{day("2026-12-25"), Superseded, day("2027-01-29"), true}}, occ("2027-01-29")},

		// No open occurrence.
		{"no open occurrence", task(weekly, AutoDiscard), nil, "2026-12-30", nil, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := RollForward(tt.task, tt.open, day(tt.today))
			require.NoError(t, err)
			assert.Equal(t, tt.closed, got.Closed)
			assert.Equal(t, tt.want, got.Open)

			again, err := RollForward(tt.task, got.Open, day(tt.today))
			require.NoError(t, err)
			assert.Empty(t, again.Closed, "roll forward is idempotent")
			assert.Equal(t, got.Open, again.Open)
		})
	}

	t.Run("paused task with an open occurrence", func(t *testing.T) {
		tk := task(weekly, AutoDiscard)
		tk.Paused = true
		_, err := RollForward(tk, occ("2026-12-02"), day("2026-12-10"))
		require.ErrorIs(t, err, ErrPaused)
	})
	t.Run("repeating occurrence without a date", func(t *testing.T) {
		_, err := RollForward(task(weekly, AutoDiscard), &Occurrence{}, day("2026-12-10"))
		require.ErrorIs(t, err, ErrInvalidTransition)
	})
	t.Run("invalid today", func(t *testing.T) {
		_, err := RollForward(task(weekly, AutoDiscard), occ("2026-12-02"), Date{})
		require.ErrorIs(t, err, ErrInvalidDate)
	})
}

func TestRollForwardLongGap(t *testing.T) {
	today := day("2026-12-05")
	windowStart := today.AddDays(-RecordWindowDays)

	checkWindow := func(t *testing.T, closed []Closed, state State) {
		t.Helper()
		require.NotEmpty(t, closed)
		assert.True(t, closed[0].Existing)
		for i, c := range closed[1:] {
			assert.False(t, c.Existing)
			assert.Equal(t, state, c.State)
			assert.False(t, c.Due.Before(windowStart), "intermediate %s outside the window", c.Due)
			assert.True(t, c.Due.Before(today))
			assert.True(t, c.Due.After(closed[i].Due), "sorted")
		}
	}

	t.Run("daily calendar, auto-discard, six years off", func(t *testing.T) {
		res, err := RollForward(task(calInterval(1, Days, "2020-01-01"), AutoDiscard), occ("2020-01-01"), today)
		require.NoError(t, err)
		checkWindow(t, res.Closed, Expired)
		assert.Len(t, res.Closed, 1+RecordWindowDays)
		assert.Equal(t, windowStart, res.Closed[1].Due)
		assert.Equal(t, occ("2026-12-05"), res.Open)
	})
	t.Run("daily calendar, stays until handled, six years off", func(t *testing.T) {
		res, err := RollForward(task(calInterval(1, Days, "2020-01-01"), StaysUntilHandled), occ("2020-01-01"), today)
		require.NoError(t, err)
		checkWindow(t, res.Closed, Superseded)
		assert.Equal(t, day("2020-01-02"), res.Closed[0].On)
		assert.Len(t, res.Closed, 1+RecordWindowDays)
		last := res.Closed[len(res.Closed)-1]
		assert.Equal(t, day("2026-12-04"), last.Due)
		assert.Equal(t, day("2026-12-05"), last.On)
		assert.Equal(t, occ("2026-12-05"), res.Open)
	})
	t.Run("daily calendar, stays until handled, end date long past", func(t *testing.T) {
		tk := task(withEnd(calInterval(1, Days, "2020-01-01"), "2021-01-01"), StaysUntilHandled)
		res, err := RollForward(tk, occ("2020-01-01"), today)
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2020-01-01"), Superseded, day("2020-01-02"), true}}, res.Closed)
		assert.Equal(t, occ("2021-01-01"), res.Open)
	})
	t.Run("weekly calendar, auto-discard, end date long past", func(t *testing.T) {
		tk := task(withEnd(calInterval(1, Weeks, "2020-01-01"), "2021-01-01"), AutoDiscard)
		res, err := RollForward(tk, occ("2020-01-01"), today)
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2020-01-01"), Expired, day("2020-01-01"), true}}, res.Closed)
		assert.Nil(t, res.Open)
	})
	t.Run("yearly calendar, stays until handled, sparse rule", func(t *testing.T) {
		res, err := RollForward(task(calInterval(1, Years, "2000-06-01"), StaysUntilHandled), occ("2000-06-01"), today)
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2000-06-01"), Superseded, day("2001-06-01"), true}}, res.Closed)
		assert.Equal(t, occ("2026-06-01"), res.Open)
	})
	t.Run("daily after completion, auto-discard, six years off", func(t *testing.T) {
		res, err := RollForward(task(afterDone(1, Days, "2020-01-01"), AutoDiscard), occ("2020-01-01"), today)
		require.NoError(t, err)
		checkWindow(t, res.Closed, Expired)
		assert.Len(t, res.Closed, 1+RecordWindowDays)
		assert.Equal(t, occ("2026-12-05"), res.Open)
	})
	t.Run("monthly after completion, auto-discard, from year 1", func(t *testing.T) {
		res, err := RollForward(task(afterDone(1, Months, "0001-01-31"), AutoDiscard), occ("0001-01-31"), today)
		require.NoError(t, err)
		checkWindow(t, res.Closed, Expired)
		assert.Len(t, res.Closed, 1+12)
		assert.Equal(t, occ("2026-12-28"), res.Open)
	})
	t.Run("daily calendar, stays until handled, from year 1 to year 9999", func(t *testing.T) {
		res, err := RollForward(task(calInterval(1, Days, "0001-01-01"), StaysUntilHandled), occ("0001-01-01"), day("9999-12-31"))
		require.NoError(t, err)
		assert.Len(t, res.Closed, 1+RecordWindowDays)
		assert.Equal(t, occ("9999-12-31"), res.Open)
	})
	t.Run("series runs past the supported range", func(t *testing.T) {
		res, err := RollForward(task(calInterval(1, Years, "9999-06-01"), AutoDiscard), occ("9999-06-01"), day("9999-12-31"))
		require.NoError(t, err)
		assert.Len(t, res.Closed, 1)
		assert.Nil(t, res.Open)
	})
}

// The three "Edge cases (decided)" of the product specification.
func TestDecidedEdgeCases(t *testing.T) {
	t.Run("calendar, stays until handled, next arrives while previous is open: appears once", func(t *testing.T) {
		tk := task(calWeekdays(1, "2026-11-30", time.Monday, time.Thursday), StaysUntilHandled)
		res, err := RollForward(tk, occ("2026-12-03"), day("2026-12-07"))
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2026-12-03"), Superseded, day("2026-12-07"), true}}, res.Closed)
		assert.Equal(t, occ("2026-12-07"), res.Open)
		assert.False(t, Superseded.Visible())
	})
	t.Run("after completion, auto-discard: next is one interval after the missed date", func(t *testing.T) {
		tk := task(afterDone(1, Months, "2026-11-10"), AutoDiscard)
		res, err := RollForward(tk, occ("2026-11-10"), day("2026-11-20"))
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2026-11-10"), Expired, day("2026-11-10"), true}}, res.Closed)
		assert.Equal(t, occ("2026-12-10"), res.Open)
	})
	t.Run("completing early, calendar: closes the upcoming one, the one after stays on its date", func(t *testing.T) {
		for _, p := range []MissPolicy{AutoDiscard, StaysUntilHandled} {
			tk := task(calNth(1, time.Wednesday, 3, "2026-03-01"), p)
			res, err := Act(tk, occ("2027-03-03"), day("2027-03-03"), Done, day("2026-12-20"))
			require.NoError(t, err)
			assert.Equal(t, []Closed{{day("2027-03-03"), Done, day("2026-12-20"), true}}, res.Closed)
			assert.Equal(t, occ("2027-06-02"), res.Open)
		}
	})
	t.Run("completing early, after completion: next counts from the day done", func(t *testing.T) {
		tk := task(afterDone(2, Weeks, "2026-12-20"), StaysUntilHandled)
		res, err := Act(tk, occ("2026-12-20"), day("2026-12-20"), Done, day("2026-12-05"))
		require.NoError(t, err)
		assert.Equal(t, occ("2026-12-19"), res.Open)
	})
}

func TestAct(t *testing.T) {
	weekly := calInterval(1, Weeks, "2026-12-02")
	tests := []struct {
		name   string
		task   Task
		open   *Occurrence
		how    State
		today  string
		closed []Closed
		want   *Occurrence
	}{
		{"one-off done", task(oneOff(ScheduledDay, "2026-12-12"), StaysUntilHandled), occ("2026-12-12"), Done, "2026-12-10",
			[]Closed{{day("2026-12-12"), Done, day("2026-12-10"), true}}, nil},
		{"undated one-off discarded", task(oneOff(NoDate, ""), StaysUntilHandled), &Occurrence{}, Discarded, "2026-12-10",
			[]Closed{{Date{}, Discarded, day("2026-12-10"), true}}, nil},
		{"after completion, done late", task(afterDone(1, Months, "2026-12-01"), StaysUntilHandled), occ("2026-12-01"), Done, "2026-12-05",
			[]Closed{{day("2026-12-01"), Done, day("2026-12-05"), true}}, occ("2027-01-05")},
		{"after completion, discarded counts from the discard day", task(afterDone(1, Months, "2026-12-01"), AutoDiscard), occ("2026-12-01"), Discarded, "2026-12-01",
			[]Closed{{day("2026-12-01"), Discarded, day("2026-12-01"), true}}, occ("2027-01-01")},
		{"after completion, done, next beyond end date", task(withEnd(afterDone(1, Months, "2026-12-01"), "2026-12-31"), StaysUntilHandled), occ("2026-12-01"), Done, "2026-12-03",
			[]Closed{{day("2026-12-01"), Done, day("2026-12-03"), true}}, nil},
		{"calendar, done on the day", task(weekly, AutoDiscard), occ("2026-12-09"), Done, "2026-12-09",
			[]Closed{{day("2026-12-09"), Done, day("2026-12-09"), true}}, occ("2026-12-16")},
		{"calendar, stays, done late before the next arrives", task(weekly, StaysUntilHandled), occ("2026-12-02"), Done, "2026-12-08",
			[]Closed{{day("2026-12-02"), Done, day("2026-12-08"), true}}, occ("2026-12-09")},
		{"after completion, stays, done long after its date", task(afterDone(1, Weeks, "2026-01-01"), StaysUntilHandled), occ("2026-01-01"), Done, "2026-12-05",
			[]Closed{{day("2026-01-01"), Done, day("2026-12-05"), true}}, occ("2026-12-12")},
		{"calendar, auto-discard, done on its last day", task(weekly, AutoDiscard), occ("2026-12-02"), Done, "2026-12-02",
			[]Closed{{day("2026-12-02"), Done, day("2026-12-02"), true}}, occ("2026-12-09")},
		{"calendar, stays, done after its date, next not yet arrived", task(weekly, StaysUntilHandled), occ("2026-12-09"), Discarded, "2026-12-15",
			[]Closed{{day("2026-12-09"), Discarded, day("2026-12-15"), true}}, occ("2026-12-16")},
		{"calendar, discarded, end date before the next", task(withEnd(weekly, "2026-12-15"), AutoDiscard), occ("2026-12-09"), Discarded, "2026-12-05",
			[]Closed{{day("2026-12-09"), Discarded, day("2026-12-05"), true}}, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := Act(tt.task, tt.open, seenOf(tt.open), tt.how, day(tt.today))
			require.NoError(t, err)
			assert.Equal(t, tt.closed, got.Closed)
			assert.Equal(t, tt.want, got.Open)
		})
	}

	t.Run("a member cannot expire or supersede", func(t *testing.T) {
		for _, how := range []State{Open, Expired, Superseded, State(0)} {
			_, err := Act(task(weekly, AutoDiscard), occ("2026-12-09"), day("2026-12-09"), how, day("2026-12-09"))
			require.ErrorIs(t, err, ErrInvalidTransition, how)
		}
	})
	t.Run("paused", func(t *testing.T) {
		_, err := Act(paused(task(weekly, AutoDiscard)), occ("2026-12-09"), day("2026-12-09"), Done, day("2026-12-09"))
		require.ErrorIs(t, err, ErrPaused)
	})
	t.Run("repeating occurrence without a date", func(t *testing.T) {
		_, err := Act(task(weekly, AutoDiscard), &Occurrence{}, Date{}, Done, day("2026-12-09"))
		require.ErrorIs(t, err, ErrInvalidTransition)
	})
}

// Act rolls forward itself and refuses an occurrence that is no longer the
// open one (finding 2 of the scheduling engine review).
func TestActOnStale(t *testing.T) {
	weekly := calInterval(1, Weeks, "2026-12-02")
	tests := []struct {
		name  string
		task  Task
		open  *Occurrence
		today string
	}{
		// Reviewer probe TestProbeActOnStaleAutoDiscard.
		{"calendar, auto-discard, day passed", task(weekly, AutoDiscard), occ("2026-12-02"), "2026-12-20"},
		{"calendar, auto-discard, day after", task(weekly, AutoDiscard), occ("2026-12-02"), "2026-12-03"},
		{"after completion, auto-discard, day passed", task(afterDone(1, Weeks, "2026-12-01"), AutoDiscard), occ("2026-12-01"), "2026-12-05"},
		{"one-off, auto-discard, day passed", task(oneOff(ScheduledDay, "2026-12-01"), AutoDiscard), occ("2026-12-01"), "2026-12-05"},
		{"calendar, stays, superseded by a newer one", task(weekly, StaysUntilHandled), occ("2026-12-02"), "2026-12-10"},
		{"calendar, stays, superseded twice", task(weekly, StaysUntilHandled), occ("2026-12-02"), "2026-12-20"},
		{"no open occurrence", task(weekly, AutoDiscard), nil, "2026-12-20"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			for _, how := range []State{Done, Discarded} {
				res, err := Act(tt.task, tt.open, seenOf(tt.open), how, day(tt.today))
				require.ErrorIs(t, err, ErrStale)
				assert.Empty(t, res.Closed)
				assert.Nil(t, res.Open)
			}
			if tt.open == nil {
				return
			}
			// The service's recovery: roll forward, store, act on the new one.
			rolled, err := RollForward(tt.task, tt.open, day(tt.today))
			require.NoError(t, err)
			require.NotEmpty(t, rolled.Closed)
			if rolled.Open != nil {
				_, err = Act(tt.task, rolled.Open, rolled.Open.Due, Done, day(tt.today))
				require.NoError(t, err)
			}
		})
	}
}

func TestPauseAndResume(t *testing.T) {
	weekly := calInterval(1, Weeks, "2026-12-02")

	t.Run("pause closes a future open occurrence silently", func(t *testing.T) {
		res, err := Pause(task(weekly, AutoDiscard), occ("2026-12-09"), day("2026-12-05"))
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2026-12-09"), Discarded, day("2026-12-05"), true}}, res.Closed)
		assert.Nil(t, res.Open)
	})
	t.Run("pause rolls forward first", func(t *testing.T) {
		res, err := Pause(task(weekly, AutoDiscard), occ("2026-12-02"), day("2026-12-10"))
		require.NoError(t, err)
		assert.Equal(t, []Closed{
			{day("2026-12-02"), Expired, day("2026-12-02"), true},
			{day("2026-12-09"), Expired, day("2026-12-09"), false},
			{day("2026-12-16"), Discarded, day("2026-12-10"), false},
		}, res.Closed)
		assert.Nil(t, res.Open)
	})
	t.Run("pause an after-completion task that is still open from earlier", func(t *testing.T) {
		res, err := Pause(task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled), occ("2026-11-01"), day("2026-12-05"))
		require.NoError(t, err)
		assert.Equal(t, []Closed{{day("2026-11-01"), Discarded, day("2026-12-05"), true}}, res.Closed)
	})
	t.Run("a series with nothing open has ended: it is not paused", func(t *testing.T) {
		_, err := Pause(task(weekly, AutoDiscard), nil, day("2026-12-05"))
		require.ErrorIs(t, err, ErrEnded)
	})
	t.Run("a series whose last date passes as it is brought up to date has ended", func(t *testing.T) {
		_, err := Pause(task(withEnd(weekly, "2026-12-03"), AutoDiscard), occ("2026-12-02"), day("2026-12-10"))
		require.ErrorIs(t, err, ErrEnded)
	})
	t.Run("an after-completion task past its end date has ended", func(t *testing.T) {
		_, err := Pause(task(withEnd(afterDone(1, Months, "2026-11-01"), "2026-11-15"), StaysUntilHandled), nil, day("2026-12-05"))
		require.ErrorIs(t, err, ErrEnded)
	})
	t.Run("one-off tasks cannot be paused", func(t *testing.T) {
		_, err := Pause(task(oneOff(ScheduledDay, "2026-12-12"), AutoDiscard), occ("2026-12-12"), day("2026-12-05"))
		require.ErrorIs(t, err, ErrNotRepeating)
		_, err = Resume(task(oneOff(ScheduledDay, "2026-12-12"), AutoDiscard), day("2026-12-05"))
		require.ErrorIs(t, err, ErrNotRepeating)
	})
	t.Run("pausing twice", func(t *testing.T) {
		tk := task(weekly, AutoDiscard)
		tk.Paused = true
		_, err := Pause(tk, nil, day("2026-12-05"))
		require.ErrorIs(t, err, ErrPaused)
	})

	pausedStays := func(s Schedule) Task { return paused(task(s, StaysUntilHandled)) }
	resumes := []struct {
		name  string
		task  Task
		today string
		want  *Occurrence
	}{
		{"calendar resumes on its calendar, on the day", pausedStays(weekly), "2026-12-16", occ("2026-12-16")},
		{"calendar resumes on its calendar, next rule date", pausedStays(weekly), "2026-12-17", occ("2026-12-23")},
		{"calendar resumes before its counted-from date", pausedStays(calWeekdays(1, "2027-01-04", time.Monday)), "2026-12-17", occ("2027-01-04")},
		{"calendar resumes after its end date", pausedStays(withEnd(weekly, "2026-12-20")), "2026-12-24", nil},
		{"after completion is due on the resume day", pausedStays(afterDone(1, Months, "2026-11-01")), "2027-02-14", occ("2027-02-14")},
		{"after completion resumes after its end date", pausedStays(withEnd(afterDone(1, Months, "2026-11-01"), "2027-01-01")), "2027-02-14", nil},
		{"after completion resumes on its end date", pausedStays(withEnd(afterDone(1, Months, "2026-11-01"), "2027-01-01")), "2027-01-01", occ("2027-01-01")},
		{"after completion resumes before its first due date", pausedStays(afterDone(1, Months, "2027-03-01")), "2027-02-14", occ("2027-02-14")},
		{"calendar resumes on its end date when the rule falls on it", pausedStays(withEnd(weekly, "2026-12-23")), "2026-12-23", occ("2026-12-23")},
		{"calendar has no date left before its end date", pausedStays(withEnd(weekly, "2026-12-22")), "2026-12-17", nil},
		{"nth weekday resumes on the first one from the resume day", pausedStays(calNth(Last, time.Friday, 1, "2026-01-01")), "2026-12-26", occ("2027-01-29")},
		{"auto-discard is resumed the same way", paused(task(weekly, AutoDiscard)), "2026-12-17", occ("2026-12-23")},
	}
	for _, tt := range resumes {
		t.Run(tt.name, func(t *testing.T) {
			res, err := Resume(tt.task, day(tt.today))
			require.NoError(t, err)
			assert.Empty(t, res.Closed)
			assert.Equal(t, tt.want, res.Open)
		})
	}
	t.Run("resume a task that is not paused", func(t *testing.T) {
		_, err := Resume(task(weekly, AutoDiscard), day("2026-12-05"))
		require.ErrorIs(t, err, ErrNotPaused)
	})
	t.Run("days, not instants: a resume on a daylight-saving day is that day", func(t *testing.T) {
		// 25 October 2026 is 25 hours long in Paris; the engine sees the day.
		res, err := Resume(paused(task(calInterval(1, Days, "2026-10-01"), AutoDiscard)), day("2026-10-25"))
		require.NoError(t, err)
		assert.Equal(t, occ("2026-10-25"), res.Open)
		res, err = Resume(paused(task(afterDone(1, Days, "2026-03-01"), StaysUntilHandled)), day("2026-03-29"))
		require.NoError(t, err)
		assert.Equal(t, occ("2026-03-29"), res.Open)
	})
}

func TestDelete(t *testing.T) {
	weekly := calInterval(1, Weeks, "2026-12-02")
	t.Run("a one-off task's open occurrence is closed silently", func(t *testing.T) {
		res, err := Delete(task(oneOff(NoDate, ""), StaysUntilHandled), &Occurrence{}, day("2026-12-05"))
		require.NoError(t, err)
		assert.Equal(t, []Closed{{Date{}, Discarded, day("2026-12-05"), true}}, res.Closed)
		assert.Nil(t, res.Open)
	})
	t.Run("a repeating task is rolled forward first, and nothing follows", func(t *testing.T) {
		res, err := Delete(task(weekly, AutoDiscard), occ("2026-12-02"), day("2026-12-10"))
		require.NoError(t, err)
		assert.Equal(t, []Closed{
			{day("2026-12-02"), Expired, day("2026-12-02"), true},
			{day("2026-12-09"), Expired, day("2026-12-09"), false},
			{day("2026-12-16"), Discarded, day("2026-12-10"), false},
		}, res.Closed)
		assert.Nil(t, res.Open)
	})
	t.Run("a finished task has nothing to close", func(t *testing.T) {
		res, err := Delete(task(oneOff(ScheduledDay, "2026-12-09"), AutoDiscard), nil, day("2026-12-10"))
		require.NoError(t, err)
		assert.Empty(t, res.Closed)
		assert.Nil(t, res.Open)
	})
	t.Run("a paused task has nothing to close", func(t *testing.T) {
		res, err := Delete(paused(task(weekly, AutoDiscard)), nil, day("2026-12-10"))
		require.NoError(t, err)
		assert.Empty(t, res.Closed)
		assert.Nil(t, res.Open)
		_, err = Delete(paused(task(weekly, AutoDiscard)), occ("2026-12-16"), day("2026-12-10"))
		require.ErrorIs(t, err, ErrPaused, "a paused task never has one")
	})
}
