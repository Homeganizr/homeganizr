package schedule

import (
	"errors"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestScheduleValidate(t *testing.T) {
	mod := func(s Schedule, f func(*Schedule)) Schedule { f(&s); return s }
	cal := calInterval(1, Weeks, "2026-12-02")
	tests := []struct {
		name  string
		s     Schedule
		field string
	}{
		{"zero schedule", Schedule{}, "kind"},
		{"unknown kind", Schedule{Kind: Kind(9)}, "kind"},
		{"one-off without mode", Schedule{Kind: OneOffKind}, "oneOff.mode"},
		{"one-off on a day without date", oneOff(ScheduledDay, ""), "oneOff.date"},
		{"one-off deadline without date", oneOff(Deadline, ""), "oneOff.date"},
		{"one-off no date with a date", oneOff(NoDate, "2026-12-02"), "oneOff.date"},
		{"one-off with impossible date", Schedule{Kind: OneOffKind, OneOff: OneOff{Mode: ScheduledDay, Date: Date{Year: 2027, Month: time.February, Day: 29}}}, "oneOff.date"},
		{"one-off with a calendar rule too", mod(oneOff(NoDate, ""), func(s *Schedule) { s.Calendar = cal.Calendar }), "kind"},
		{"after completion without unit", afterDone(1, 0, "2026-12-02"), "afterCompletion.interval.unit"},
		{"after completion every 0", afterDone(0, Days, "2026-12-02"), "afterCompletion.interval.every"},
		{"after completion every too many", afterDone(MaxEvery+1, Days, "2026-12-02"), "afterCompletion.interval.every"},
		{"after completion without first due", afterDone(1, Days, ""), "afterCompletion.firstDue"},
		{"after completion end before first due", withEnd(afterDone(1, Days, "2026-12-02"), "2026-12-01"), "afterCompletion.end"},
		{"after completion with a one-off too", mod(afterDone(1, Days, "2026-12-02"), func(s *Schedule) { s.OneOff.Mode = NoDate }), "kind"},
		{"calendar without pattern", Schedule{Kind: CalendarKind, Calendar: Calendar{Every: 1, From: day("2026-12-02")}}, "calendar.pattern"},
		{"calendar every 0", mod(cal, func(s *Schedule) { s.Calendar.Every = 0 }), "calendar.every"},
		{"calendar without counted-from", mod(cal, func(s *Schedule) { s.Calendar.From = Date{} }), "calendar.from"},
		{"calendar with invalid counted-from", mod(cal, func(s *Schedule) { s.Calendar.From = Date{Year: 2026, Month: 13, Day: 1} }), "calendar.from"},
		{"calendar end before counted-from", withEnd(cal, "2026-12-01"), "calendar.end"},
		{"calendar invalid end", mod(cal, func(s *Schedule) { s.Calendar.End = Date{Year: 2026, Month: 4, Day: 31} }), "calendar.end"},
		{"calendar with an after-completion rule too", mod(cal, func(s *Schedule) { s.AfterCompletion.FirstDue = day("2026-12-02") }), "kind"},
		{"interval without unit", mod(cal, func(s *Schedule) { s.Calendar.Unit = 0 }), "calendar.unit"},
		{"weekdays without any", calWeekdays(1, "2026-12-02"), "calendar.weekdays"},
		{"weekdays repeated", calWeekdays(1, "2026-12-02", time.Monday, time.Monday), "calendar.weekdays"},
		{"weekdays out of range", calWeekdays(1, "2026-12-02", time.Weekday(7)), "calendar.weekdays"},
		{"weekdays with a unit", mod(calWeekdays(1, "2026-12-02", time.Monday), func(s *Schedule) { s.Calendar.Unit = Weeks }), "calendar.unit"},
		{"day of month 0", calDayOfMonth(0, 1, "2026-12-02"), "calendar.dayOfMonth"},
		{"day of month 32", calDayOfMonth(32, 1, "2026-12-02"), "calendar.dayOfMonth"},
		{"day of month with weekdays", mod(calDayOfMonth(3, 1, "2026-12-02"), func(s *Schedule) { s.Calendar.Weekdays = []time.Weekday{time.Monday} }), "calendar.weekdays"},
		{"nth weekday ordinal 0", calNth(0, time.Monday, 1, "2026-12-02"), "calendar.ordinal"},
		{"nth weekday ordinal 5: there is no fifth", calNth(5, time.Monday, 1, "2026-12-02"), "calendar.ordinal"},
		{"nth weekday ordinal 6", calNth(6, time.Monday, 1, "2026-12-02"), "calendar.ordinal"},
		{"nth weekday without weekday", mod(calNth(1, time.Monday, 1, "2026-12-02"), func(s *Schedule) { s.Calendar.Weekday = nil }), "calendar.weekday"},
		{"nth weekday weekday 7", calNth(1, time.Weekday(7), 1, "2026-12-02"), "calendar.weekday"},
		{"day of month with a weekday", mod(calDayOfMonth(15, 1, "2026-12-01"), func(s *Schedule) { s.Calendar.Weekday = ptr(time.Friday) }), "calendar.weekday"},
		{"day of month with a stray Sunday", mod(calDayOfMonth(15, 1, "2026-12-01"), func(s *Schedule) { s.Calendar.Weekday = ptr(time.Sunday) }), "calendar.weekday"},
		{"interval with a weekday", mod(cal, func(s *Schedule) { s.Calendar.Weekday = ptr(time.Monday) }), "calendar.weekday"},
		{"weekdays with a weekday", mod(calWeekdays(1, "2026-12-02", time.Monday), func(s *Schedule) { s.Calendar.Weekday = ptr(time.Monday) }), "calendar.weekday"},
		{"one-off with only a calendar weekday", mod(oneOff(NoDate, ""), func(s *Schedule) { s.Calendar.Weekday = ptr(time.Sunday) }), "kind"},
		{"nth weekday ordinal -2", calNth(-2, time.Monday, 1, "2026-12-02"), "calendar.ordinal"},
		{"nth weekday bad weekday", calNth(1, time.Weekday(-1), 1, "2026-12-02"), "calendar.weekday"},
		{"nth weekday with day of month", mod(calNth(1, time.Monday, 1, "2026-12-02"), func(s *Schedule) { s.Calendar.DayOfMonth = 3 }), "calendar.dayOfMonth"},
		{"interval with ordinal", mod(cal, func(s *Schedule) { s.Calendar.Ordinal = 1 }), "calendar.ordinal"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := tt.s.Validate()
			require.ErrorIs(t, err, ErrInvalid)
			var ve *ValidationError
			require.True(t, errors.As(err, &ve))
			assert.Equal(t, tt.field, ve.Field)
			assert.Contains(t, err.Error(), tt.field)

			// Every entry point rejects it.
			today := day("2026-12-05")
			tk := task(tt.s, AutoDiscard)
			good := task(oneOff(NoDate, ""), AutoDiscard)
			_, err = Create(tk, today)
			assert.ErrorIs(t, err, ErrInvalid)
			_, err = Preview(tk, today, 3)
			assert.ErrorIs(t, err, ErrInvalid)
			_, err = RollForward(tk, occ("2026-12-02"), today)
			assert.ErrorIs(t, err, ErrInvalid)
			_, err = Act(tk, occ("2026-12-02"), day("2026-12-02"), Done, today)
			assert.ErrorIs(t, err, ErrInvalid)
			_, err = Edit(good, &Occurrence{}, tk, today)
			assert.ErrorIs(t, err, ErrInvalid)
			_, err = Edit(tk, occ("2026-12-02"), good, today)
			assert.ErrorIs(t, err, ErrInvalid)
		})
	}

	valid := []Schedule{
		oneOff(ScheduledDay, "2026-12-02"), oneOff(Deadline, "2026-12-02"), oneOff(NoDate, ""),
		afterDone(MaxEvery, Years, "2026-12-02"), withEnd(afterDone(1, Days, "2026-12-02"), "2026-12-02"),
		cal, calWeekdays(1, "2026-12-02", time.Sunday, time.Saturday), calDayOfMonth(31, 1, "2026-12-02"),
		calNth(Last, time.Sunday, 1, "2026-12-02"), calNth(4, time.Saturday, 12, "2026-12-02"),
		calNth(1, time.Sunday, 1, "2026-12-02"),
	}
	for _, s := range valid {
		assert.NoError(t, s.Validate(), "%+v", s)
	}
}

func TestTaskValidate(t *testing.T) {
	assert.NoError(t, task(oneOff(NoDate, ""), StaysUntilHandled).Validate())
	assert.ErrorIs(t, task(oneOff(NoDate, ""), MissPolicy(0)).Validate(), ErrInvalid)
	paused := task(oneOff(NoDate, ""), AutoDiscard)
	paused.Paused = true
	assert.ErrorIs(t, paused.Validate(), ErrInvalid)
}

func TestDefaultsAndVisibility(t *testing.T) {
	assert.Equal(t, AutoDiscard, DefaultMissPolicy(CalendarKind))
	assert.Equal(t, StaysUntilHandled, DefaultMissPolicy(AfterCompletionKind))
	assert.Equal(t, StaysUntilHandled, DefaultMissPolicy(OneOffKind))

	visible := map[State]bool{Open: true, Done: true, Discarded: false, Expired: false, Superseded: false}
	for s, v := range visible {
		assert.Equal(t, v, s.Visible(), s.String())
	}
	assert.True(t, CalendarKind.Repeating())
	assert.False(t, OneOffKind.Repeating())
}
