package schedule

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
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
		{calNth(5, time.Friday, 1, "2026-03-01"), "The fifth Friday of the month, every month. Months without one are skipped.",
			"Counted from Sunday 1 March 2026. Fixed to the calendar: doing it early or late never moves the next one."},
	}
	for _, tt := range tests {
		t.Run(tt.want, func(t *testing.T) {
			got, err := Describe(tt.s)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
			note, err := Note(tt.s)
			require.NoError(t, err)
			assert.Equal(t, tt.note, note)
		})
	}

	_, err := Describe(Schedule{})
	require.ErrorIs(t, err, ErrInvalid)
	_, err = Note(Schedule{})
	require.ErrorIs(t, err, ErrInvalid)
}

func TestOrdinalNumber(t *testing.T) {
	want := map[int]string{1: "1st", 2: "2nd", 3: "3rd", 4: "4th", 11: "11th", 12: "12th", 13: "13th", 21: "21st", 22: "22nd", 23: "23rd", 30: "30th", 31: "31st"}
	for n, s := range want {
		assert.Equal(t, s, ordinalNumber(n))
	}
}
