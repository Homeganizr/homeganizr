package schedule

import (
	"testing"
	"time"

	"golang.org/x/text/language"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

func TestDescribe(t *testing.T) {
	tests := []struct {
		s    Schedule
		want string
		note string
	}{
		{oneOff(ScheduledDay, "2026-12-12"), "Once, on Saturday 12 December 2026.", ""},
		{oneOff(Deadline, "2027-03-14"), "Once, by Sunday 14 March 2027.", ""},
		{oneOff(NoDate, ""), "Once, whenever it gets done.", "No date. It waits on the list."},
		{afterDone(1, Months, "2026-12-12"), "Every month, counted from the day it was last done.",
			"First due Saturday 12 December 2026. Done early or late, the next one moves with it."},
		{afterDone(2, Weeks, "2026-12-12"), "Every 2 weeks, counted from the day it was last done.",
			"First due Saturday 12 December 2026. Done early or late, the next one moves with it."},
		{withEnd(afterDone(3, Days, "2026-12-12"), "2027-12-31"), "Every 3 days, counted from the day it was last done. Until Friday 31 December 2027.",
			"First due Saturday 12 December 2026. Done early or late, the next one moves with it."},
		{calInterval(2, Weeks, "2026-03-01"), "Every 2 weeks, counted from Sunday 1 March 2026.",
			"Fixed to the calendar: doing it early or late never moves the next one."},
		{calInterval(1, Years, "2024-02-29"), "Every year, counted from Thursday 29 February 2024.",
			"Fixed to the calendar: doing it early or late never moves the next one."},
		{calWeekdays(1, "2026-03-01", time.Thursday, time.Monday), "Monday and Thursday, every week.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{calWeekdays(2, "2026-03-01", time.Sunday, time.Friday, time.Monday, time.Wednesday), "Monday, Wednesday, Friday and Sunday, every 2 weeks.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{calWeekdays(1, "2026-03-01", time.Saturday), "Saturday, every week.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{calDayOfMonth(15, 2, "2026-03-01"), "The 15th of the month, every 2 months.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{calDayOfMonth(2, 6, "2026-03-01"), "The 2nd of the month, every 6 months.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{calDayOfMonth(31, 1, "2026-03-01"), "The 31st of the month, every month. In shorter months, the last day.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{calNth(1, time.Wednesday, 3, "2026-03-01"), "The first Wednesday of the month, every 3 months.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{withEnd(calNth(Last, time.Friday, 1, "2026-03-01"), "2028-12-31"), "The last Friday of the month, every month. Until Sunday 31 December 2028.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
		{calNth(4, time.Sunday, 1, "2026-03-01"), "The fourth Sunday of the month, every month.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
	}
	for _, tt := range tests {
		t.Run(tt.want, func(t *testing.T) {
			got, err := Describe(tt.s, language.English)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
			note, err := Note(tt.s, language.English)
			require.NoError(t, err)
			assert.Equal(t, tt.note, note)
		})
	}

	_, err := Describe(Schedule{}, language.English)
	require.ErrorIs(t, err, ErrInvalid)
	_, err = Note(Schedule{}, language.English)
	require.ErrorIs(t, err, ErrInvalid)
}

// TestDescribeEveryPlural covers each unit's "every" phrase in both English
// plural forms, in every pattern that uses it.
func TestDescribeEveryPlural(t *testing.T) {
	tests := []struct {
		s    Schedule
		want string
	}{
		{afterDone(1, Days, "2026-12-12"), "Every day, counted from the day it was last done."},
		{afterDone(3, Days, "2026-12-12"), "Every 3 days, counted from the day it was last done."},
		{afterDone(1, Weeks, "2026-12-12"), "Every week, counted from the day it was last done."},
		{afterDone(2, Weeks, "2026-12-12"), "Every 2 weeks, counted from the day it was last done."},
		{afterDone(1, Months, "2026-12-12"), "Every month, counted from the day it was last done."},
		{afterDone(12, Months, "2026-12-12"), "Every 12 months, counted from the day it was last done."},
		{afterDone(1, Years, "2026-12-12"), "Every year, counted from the day it was last done."},
		{afterDone(MaxEvery, Years, "2026-12-12"), "Every 999 years, counted from the day it was last done."},
		{calInterval(1, Days, "2026-03-01"), "Every day, counted from Sunday 1 March 2026."},
		{calInterval(10, Days, "2026-03-01"), "Every 10 days, counted from Sunday 1 March 2026."},
		{calInterval(1, Weeks, "2026-03-01"), "Every week, counted from Sunday 1 March 2026."},
		{calInterval(1, Months, "2026-03-01"), "Every month, counted from Sunday 1 March 2026."},
		{calInterval(6, Months, "2026-03-01"), "Every 6 months, counted from Sunday 1 March 2026."},
		{calInterval(2, Years, "2026-03-01"), "Every 2 years, counted from Sunday 1 March 2026."},
		{calWeekdays(3, "2026-03-01", time.Tuesday, time.Wednesday, time.Monday), "Monday, Tuesday and Wednesday, every 3 weeks."},
		{calDayOfMonth(1, 1, "2026-03-01"), "The 1st of the month, every month."},
		{calDayOfMonth(3, 1, "2026-03-01"), "The 3rd of the month, every month."},
		{calDayOfMonth(11, 1, "2026-03-01"), "The 11th of the month, every month."},
		{calDayOfMonth(22, 1, "2026-03-01"), "The 22nd of the month, every month."},
		{calDayOfMonth(28, 1, "2026-03-01"), "The 28th of the month, every month."},
		{calDayOfMonth(29, 3, "2026-03-01"), "The 29th of the month, every 3 months. In shorter months, the last day."},
		{calDayOfMonth(30, 1, "2026-03-01"), "The 30th of the month, every month. In shorter months, the last day."},
		{calNth(2, time.Tuesday, 2, "2026-03-01"), "The second Tuesday of the month, every 2 months."},
		{calNth(3, time.Saturday, 1, "2026-03-01"), "The third Saturday of the month, every month."},
		{withEnd(calInterval(1, Weeks, "2026-03-01"), "2026-06-01"), "Every week, counted from Sunday 1 March 2026. Until Monday 1 June 2026."},
		{withEnd(calDayOfMonth(31, 1, "2026-03-01"), "2027-01-31"), "The 31st of the month, every month. In shorter months, the last day. Until Sunday 31 January 2027."},
	}
	for _, tt := range tests {
		t.Run(tt.want, func(t *testing.T) {
			got, err := Describe(tt.s, language.English)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
		})
	}
}

func TestLongDate(t *testing.T) {
	assert.Equal(t, "Saturday 12 December 2026", LongDate(day("2026-12-12"), language.English))
	assert.Equal(t, "Sunday 1 March 2026", LongDate(day("2026-03-01"), language.English))
	assert.Equal(t, "Monday 1 January 2024", LongDate(day("2024-01-01"), language.English))
}

// A date that does not exist has no long form, and asking for one is safe.
func TestLongDateOfAnInvalidDate(t *testing.T) {
	for _, d := range []Date{{}, {Year: 2026, Month: 2, Day: 30}, {Year: 2026, Month: 13, Day: 1}, {Year: 0, Month: 1, Day: 1}, {Year: 10000, Month: 1, Day: 1}} {
		for _, lang := range []language.Tag{language.English, language.French, language.Spanish} {
			assert.NotPanics(t, func() { assert.Empty(t, LongDate(d, lang), "%+v in %s", d, lang) })
		}
	}
}

// TestDescribeFallsBackToEnglish: a language with no catalogue gets English.
func TestDescribeFallsBackToEnglish(t *testing.T) {
	s := calNth(1, time.Wednesday, 3, "2026-03-01")
	got, err := Describe(s, language.German)
	require.NoError(t, err)
	assert.Equal(t, "The first Wednesday of the month, every 3 months.", got)
	got, err = Describe(s, language.Und)
	require.NoError(t, err)
	assert.Equal(t, "The first Wednesday of the month, every 3 months.", got)
}

// TestDescribeEveryLanguageRenders renders every pattern in every supported
// language and fails on a placeholder left unfilled, whatever the
// catalogues hold.
func TestDescribeEveryLanguageRenders(t *testing.T) {
	schedules := []Schedule{
		oneOff(ScheduledDay, "2026-12-12"), oneOff(Deadline, "2027-03-14"), oneOff(NoDate, ""),
		withEnd(afterDone(3, Days, "2026-12-12"), "2027-12-31"), afterDone(1, Years, "2026-12-12"),
		calInterval(2, Weeks, "2026-03-01"), calInterval(1, Months, "2026-03-01"),
		calWeekdays(2, "2026-03-01", time.Sunday, time.Friday, time.Monday), calWeekdays(1, "2026-03-01", time.Monday, time.Thursday),
		calDayOfMonth(1, 1, "2026-03-01"), calDayOfMonth(31, 2, "2026-03-01"),
		calNth(1, time.Wednesday, 3, "2026-03-01"), calNth(2, time.Monday, 1, "2026-03-01"), calNth(3, time.Monday, 1, "2026-03-01"),
		calNth(4, time.Monday, 1, "2026-03-01"), withEnd(calNth(Last, time.Friday, 1, "2026-03-01"), "2028-12-31"),
	}
	for _, lang := range []language.Tag{language.English, language.French, language.Spanish} {
		for _, s := range schedules {
			got, err := Describe(s, lang)
			require.NoError(t, err)
			note, err := Note(s, lang)
			require.NoError(t, err)
			for _, text := range []string{got, note} {
				assert.NotContains(t, text, "<no value>", lang.String())
				assert.NotContains(t, text, "{{", lang.String())
				assert.NotRegexp(t, `(schedule|date|list)\.[a-z0-9_]`, text, "%s: a message id instead of its text", lang)
			}
		}
	}
}

// A task's time of day is in its sentence, written in the member's time
// format: whole inside a one-off sentence, as a sentence of its own after a
// repeating rule (and before its end date).
func TestDescribeAt(t *testing.T) {
	for _, c := range []struct {
		s     Schedule
		at    string
		clock i18n.TimeFormat
		want  string
	}{
		{oneOff(ScheduledDay, "2026-12-12"), "08:00", i18n.H12, "Once, on Saturday 12 December 2026, at 8:00 AM."},
		{oneOff(ScheduledDay, "2026-12-12"), "08:00", i18n.H24, "Once, on Saturday 12 December 2026, at 08:00."},
		{oneOff(Deadline, "2027-03-14"), "17:30", i18n.H12, "Once, by Sunday 14 March 2027, at 5:30 PM."},
		{oneOff(Deadline, "2027-03-14"), "17:30", i18n.H24, "Once, by Sunday 14 March 2027, at 17:30."},
		{oneOff(ScheduledDay, "2026-12-12"), "00:05", i18n.H12, "Once, on Saturday 12 December 2026, at 12:05 AM."},
		{oneOff(ScheduledDay, "2026-12-12"), "12:00", i18n.H12, "Once, on Saturday 12 December 2026, at 12:00 PM."},
		{oneOff(ScheduledDay, "2026-12-12"), "23:59", i18n.H12, "Once, on Saturday 12 December 2026, at 11:59 PM."},
		{oneOff(ScheduledDay, "2026-12-12"), "00:00", i18n.H24, "Once, on Saturday 12 December 2026, at 00:00."},
		{afterDone(1, Months, "2026-12-12"), "08:00", i18n.H12, "Every month, counted from the day it was last done. At 8:00 AM."},
		{withEnd(afterDone(3, Days, "2026-12-12"), "2027-12-31"), "21:15", i18n.H24,
			"Every 3 days, counted from the day it was last done. At 21:15. Until Friday 31 December 2027."},
		{calDayOfMonth(31, 1, "2026-03-01"), "07:00", i18n.H12, "The 31st of the month, every month. In shorter months, the last day. At 7:00 AM."},
		{calWeekdays(1, "2026-03-01", time.Thursday, time.Monday), "", i18n.H12, "Monday and Thursday, every week."},
	} {
		var at TimeOfDay
		if c.at != "" {
			at = mustTime(t, c.at)
		}
		got, err := DescribeAt(c.s, at, c.clock, language.English)
		require.NoError(t, err)
		assert.Equal(t, c.want, got)
	}
	_, err := DescribeAt(oneOff(NoDate, ""), mustTime(t, "08:00"), i18n.H12, language.English)
	require.ErrorIs(t, err, ErrInvalidTimeOfDay, "a task with no date has no time")
	got, err := DescribeAt(oneOff(NoDate, ""), TimeOfDay{}, i18n.H12, language.English)
	require.NoError(t, err)
	assert.Equal(t, "Once, whenever it gets done.", got)
}

// Every sentence with a time renders whole in every supported language,
// whatever the catalogues hold (a missing message falls back to English for
// the whole text).
func TestDescribeAtEveryLanguageRenders(t *testing.T) {
	at := mustTime(t, "13:05")
	for _, lang := range []language.Tag{language.English, language.French, language.Spanish} {
		for _, clock := range []i18n.TimeFormat{i18n.H12, i18n.H24} {
			for _, s := range []Schedule{
				oneOff(ScheduledDay, "2026-12-12"), oneOff(Deadline, "2027-03-14"),
				withEnd(afterDone(3, Days, "2026-12-12"), "2027-12-31"), calNth(1, time.Wednesday, 3, "2026-03-01"),
			} {
				got, err := DescribeAt(s, at, clock, lang)
				require.NoError(t, err)
				assert.Regexp(t, `\b0?1(3)?:05\b`, got, "%s: the time is there", lang)
				assert.NotContains(t, got, "<no value>", lang.String())
				assert.NotContains(t, got, "{{", lang.String())
				assert.NotRegexp(t, `(schedule|date|list|time)\.[a-z0-9_]`, got, "%s: a message id instead of its text", lang)
			}
		}
	}
}
