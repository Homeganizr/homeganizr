package schedule

import (
	"math/rand/v2"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestPreviewCalendarRules(t *testing.T) {
	tests := []struct {
		name  string
		s     Schedule
		today string
		n     int
		want  []Date
	}{
		{"every 3 days", calInterval(3, Days, "2026-12-01"), "2026-12-05", 3,
			days("2026-12-07", "2026-12-10", "2026-12-13")},
		{"every day, counted from today", calInterval(1, Days, "2026-12-05"), "2026-12-05", 2,
			days("2026-12-05", "2026-12-06")},
		{"every 2 weeks, counted from a past Sunday", calInterval(2, Weeks, "2026-03-01"), "2026-12-02", 3,
			days("2026-12-06", "2026-12-20", "2027-01-03")},
		{"counted from a future date", calInterval(1, Weeks, "2027-01-04"), "2026-12-02", 2,
			days("2027-01-04", "2027-01-11")},
		{"every month on the 31st never drifts", calInterval(1, Months, "2027-01-31"), "2027-01-01", 5,
			days("2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31")},
		{"every 3 months on the 31st", calInterval(3, Months, "2026-08-31"), "2026-09-01", 3,
			days("2026-11-30", "2027-02-28", "2027-05-31")},
		{"29 February yearly", calInterval(1, Years, "2024-02-29"), "2024-01-01", 5,
			days("2024-02-29", "2025-02-28", "2026-02-28", "2027-02-28", "2028-02-29")},
		{"every 2 years", calInterval(2, Years, "2025-06-10"), "2026-12-05", 2,
			days("2027-06-10", "2029-06-10")},
		{"Monday and Thursday every week", calWeekdays(1, "2026-12-02", time.Thursday, time.Monday), "2026-12-02", 3,
			days("2026-12-03", "2026-12-07", "2026-12-10")},
		{"Monday every 2 weeks, week 0 day before counted-from", calWeekdays(2, "2026-12-02", time.Monday), "2026-12-02", 3,
			days("2026-12-14", "2026-12-28", "2027-01-11")},
		{"Saturday every 2 weeks across the new year", calWeekdays(2, "2026-12-26", time.Saturday), "2026-12-26", 3,
			days("2026-12-26", "2027-01-09", "2027-01-23")},
		{"Monday and Friday every 2 weeks, week spanning the new year", calWeekdays(2, "2026-12-31", time.Monday, time.Friday), "2026-12-31", 3,
			days("2027-01-01", "2027-01-11", "2027-01-15")},
		{"Sunday every week ends the Monday week", calWeekdays(3, "2026-12-28", time.Sunday), "2026-12-28", 2,
			days("2027-01-03", "2027-01-24")},
		{"weekdays from today in an off week", calWeekdays(2, "2026-11-30", time.Wednesday), "2026-12-08", 2,
			days("2026-12-16", "2026-12-30")},
		{"the 15th every 2 months", calDayOfMonth(15, 2, "2026-03-01"), "2026-12-02", 3,
			days("2027-01-15", "2027-03-15", "2027-05-15")},
		{"the 31st every month falls back", calDayOfMonth(31, 1, "2027-01-01"), "2027-01-01", 4,
			days("2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30")},
		{"the 30th in a leap February", calDayOfMonth(30, 1, "2028-02-01"), "2028-02-01", 2,
			days("2028-02-29", "2028-03-30")},
		{"day before counted-from in month 0 does not count", calDayOfMonth(10, 1, "2026-12-15"), "2026-12-01", 2,
			days("2027-01-10", "2027-02-10")},
		{"short-month fallback still after counted-from", calDayOfMonth(30, 1, "2027-02-15"), "2027-02-01", 2,
			days("2027-02-28", "2027-03-30")},
		{"first Wednesday every 3 months", calNth(1, time.Wednesday, 3, "2026-03-01"), "2026-12-02", 3,
			days("2026-12-02", "2027-03-03", "2027-06-02")},
		{"last Friday every month", calNth(Last, time.Friday, 1, "2026-12-01"), "2026-12-01", 3,
			days("2026-12-25", "2027-01-29", "2027-02-26")},
		{"second Sunday every month across the new year", calNth(2, time.Sunday, 1, "2026-12-01"), "2026-12-14", 2,
			days("2027-01-10", "2027-02-14")},
		{"fourth Friday every month", calNth(4, time.Friday, 1, "2027-01-01"), "2027-01-01", 3,
			days("2027-01-22", "2027-02-26", "2027-03-26")},
		{"fourth Sunday of a February starting on Sunday", calNth(4, time.Sunday, 12, "2026-02-01"), "2026-02-01", 2,
			days("2026-02-22", "2027-02-28")},
		{"last Sunday of February in a leap year", calNth(Last, time.Sunday, 12, "2032-02-01"), "2032-01-01", 2,
			days("2032-02-29", "2033-02-27")},
		{"end date stops the series", withEnd(calInterval(1, Months, "2027-01-31"), "2027-03-30"), "2027-01-01", 5,
			days("2027-01-31", "2027-02-28")},
		{"end date is inclusive", withEnd(calInterval(1, Weeks, "2027-01-04"), "2027-01-18"), "2027-01-01", 5,
			days("2027-01-04", "2027-01-11", "2027-01-18")},
		{"near the end of the supported range", calInterval(1, Years, "9998-06-01"), "9998-01-01", 5,
			days("9998-06-01", "9999-06-01")},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := Preview(task(tt.s, AutoDiscard), day(tt.today), tt.n)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
		})
	}
}

func TestPreviewOtherKinds(t *testing.T) {
	tests := []struct {
		name  string
		s     Schedule
		today string
		want  []Date
	}{
		{"one-off on a day", oneOff(ScheduledDay, "2026-12-12"), "2026-12-05", days("2026-12-12")},
		{"one-off by a deadline", oneOff(Deadline, "2027-03-14"), "2026-12-05", days("2027-03-14")},
		{"one-off with no date", oneOff(NoDate, ""), "2026-12-05", nil},
		{"after completion monthly", afterDone(1, Months, "2026-12-12"), "2026-12-05",
			days("2026-12-12", "2027-01-12", "2027-02-12")},
		{"after completion from the 31st follows each previous date", afterDone(1, Months, "2027-01-31"), "2027-01-01",
			days("2027-01-31", "2027-02-28", "2027-03-28")},
		{"after completion first due today", afterDone(10, Days, "2026-12-05"), "2026-12-05",
			days("2026-12-05", "2026-12-15", "2026-12-25")},
		{"one-off on today", oneOff(ScheduledDay, "2026-12-05"), "2026-12-05", days("2026-12-05")},
		{"after completion with end", withEnd(afterDone(2, Weeks, "2026-12-07"), "2026-12-21"), "2026-12-05",
			days("2026-12-07", "2026-12-21")},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			for _, p := range []MissPolicy{AutoDiscard, StaysUntilHandled} {
				got, err := Preview(task(tt.s, p), day(tt.today), 3)
				require.NoError(t, err)
				assert.Equal(t, tt.want, got)
			}
		})
	}
	got, err := Preview(task(calInterval(1, Days, "2026-12-01"), AutoDiscard), day("2026-12-05"), 0)
	require.NoError(t, err)
	assert.Nil(t, got)
}

// Preview refuses what Create refuses, with the same error, so the editor
// never previews dates that saving would not give.
func TestPreviewRefusesWhatCreateRefuses(t *testing.T) {
	tests := []struct {
		name  string
		task  Task
		today string
		field string
	}{
		{"after completion, first due in the past", task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled), "2026-12-05", "afterCompletion.firstDue"},
		{"one-off on a past day", task(oneOff(ScheduledDay, "2026-12-04"), AutoDiscard), "2026-12-05", "oneOff.date"},
		{"one-off with a past deadline", task(oneOff(Deadline, "2026-11-04"), StaysUntilHandled), "2026-12-05", "oneOff.date"},
		{"calendar, end date before the first match", task(withEnd(calDayOfMonth(15, 1, "2027-01-01"), "2027-01-10"), AutoDiscard), "2027-01-01", "calendar.end"},
		{"calendar, end date already passed", task(withEnd(calInterval(1, Days, "2026-01-01"), "2026-06-01"), AutoDiscard), "2026-12-05", "calendar.end"},
		{"paused", paused(task(calInterval(1, Days, "2026-01-01"), AutoDiscard)), "2026-12-05", "paused"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, createErr := Create(tt.task, day(tt.today))
			_, err := Preview(tt.task, day(tt.today), 3)
			var ve *ValidationError
			require.ErrorAs(t, err, &ve)
			assert.Equal(t, tt.field, ve.Field)
			assert.Equal(t, createErr, err)
		})
	}
}

// matches is an independent, day-by-day statement of each calendar rule.
func matches(c Calendar, d Date) bool {
	if d.Before(c.From) || (!c.End.IsZero() && d.After(c.End)) {
		return false
	}
	monthDiff := (d.Year*12 + int(d.Month)) - (c.From.Year*12 + int(c.From.Month))
	switch c.Pattern {
	case EveryInterval:
		switch c.Unit {
		case Days:
			return c.From.DaysUntil(d)%c.Every == 0
		case Weeks:
			return c.From.DaysUntil(d)%(7*c.Every) == 0
		default:
			step := c.Every
			if c.Unit == Years {
				step *= 12
			}
			if monthDiff%step != 0 {
				return false
			}
			want := min(c.From.Day, DaysIn(d.Year, d.Month))
			return d.Day == want
		}
	case ChosenWeekdays:
		// Weeks start on Monday; count them from the Monday of From's week.
		toMonday := func(x Date) Date {
			for x.Weekday() != time.Monday {
				x = x.AddDays(-1)
			}
			return x
		}
		weeks := toMonday(c.From).DaysUntil(toMonday(d)) / 7
		if weeks%c.Every != 0 {
			return false
		}
		for _, w := range c.Weekdays {
			if w == d.Weekday() {
				return true
			}
		}
		return false
	case DayOfMonth:
		return monthDiff%c.Every == 0 && d.Day == min(c.DayOfMonth, DaysIn(d.Year, d.Month))
	case NthWeekday:
		if monthDiff%c.Every != 0 || d.Weekday() != *c.Weekday {
			return false
		}
		if c.Ordinal == Last {
			return d.Day+7 > DaysIn(d.Year, d.Month)
		}
		return (d.Day-1)/7+1 == c.Ordinal
	}
	return false
}

func randomCalendar(r *rand.Rand) Calendar {
	from := day("2020-01-01").AddDays(r.IntN(3000))
	c := Calendar{Pattern: Pattern(1 + r.IntN(4)), From: from}
	switch c.Pattern {
	case EveryInterval:
		c.Unit = Unit(1 + r.IntN(4))
		c.Every = 1 + r.IntN(14)
	case ChosenWeekdays:
		c.Every = 1 + r.IntN(5)
		for _, w := range r.Perm(7)[:1+r.IntN(7)] {
			c.Weekdays = append(c.Weekdays, time.Weekday(w))
		}
	case DayOfMonth:
		c.Every = 1 + r.IntN(13)
		c.DayOfMonth = 1 + r.IntN(31)
	case NthWeekday:
		c.Every = 1 + r.IntN(13)
		c.Ordinal = []int{1, 2, 3, 4, Last}[r.IntN(5)]
		c.Weekday = ptr(time.Weekday(r.IntN(7)))
	}
	if r.IntN(3) == 0 {
		c.End = from.AddDays(r.IntN(2000))
	}
	return c
}

// TestCalendarAgainstOracle checks onOrAfter against a day-by-day scan for
// many random rules and start days.
func TestCalendarAgainstOracle(t *testing.T) {
	r := rand.New(rand.NewPCG(1, 2))
	for i := range 3000 {
		c := randomCalendar(r)
		require.NoError(t, Schedule{Kind: CalendarKind, Calendar: c}.Validate())
		x := c.From.AddDays(r.IntN(2000) - 200)
		var want Date
		found := false
		for d := maxDate(x, c.From); d.Before(x.AddDays(5000)); d = d.AddDays(1) {
			if matches(c, d) {
				want, found = d, true
				break
			}
		}
		got, ok := c.onOrAfter(x)
		if !found {
			// The oracle gave up after 5000 days; the engine may still find one later.
			if ok {
				require.False(t, got.Before(x.AddDays(5000)), "case %d %+v from %s: got %s", i, c, x, got)
			}
			continue
		}
		require.True(t, ok, "case %d %+v from %s: want %s, got none", i, c, x, want)
		require.Equal(t, want, got, "case %d %+v from %s", i, c, x)
	}
}
