package schedule

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func lastDone(every int, u Unit, last, end string) Schedule {
	return Schedule{Kind: AfterCompletionKind, AfterCompletion: AfterCompletion{
		Interval: Interval{Every: every, Unit: u}, LastDone: day(last), End: day(end),
	}}
}

func TestResolveNewScheduleFindsTheFirstDueDate(t *testing.T) {
	today := day("2027-02-28")
	for _, tc := range []struct {
		name string
		in   Schedule
		want string
	}{
		{"days", lastDone(2, Days, "2027-02-27", ""), "2027-03-01"},
		{"weeks", lastDone(1, Weeks, "2027-02-25", ""), "2027-03-04"},
		{"month end shortens", lastDone(1, Months, "2027-01-31", ""), "2027-02-28"},
		{"leap day year step", lastDone(3, Years, "2024-02-29", ""), "2027-02-28"},
		{"end is inclusive", lastDone(1, Months, "2027-01-31", "2027-02-28"), "2027-02-28"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := ResolveNewSchedule(tc.in, today)
			require.NoError(t, err)
			assert.Equal(t, day(tc.want), got.AfterCompletion.FirstDue)
			assert.True(t, got.AfterCompletion.LastDone.IsZero(), "only storable fields remain")
			assert.NoError(t, got.Validate(), "the result is a valid schedule")
		})
	}
}

func TestResolveNewSchedulePassesOtherSchedulesThrough(t *testing.T) {
	today := day("2027-02-28")
	for _, s := range []Schedule{afterDone(1, Days, "2027-03-01"), oneOff(NoDate, ""), calInterval(1, Days, "2027-03-01")} {
		got, err := ResolveNewSchedule(s, today)
		require.NoError(t, err)
		assert.Equal(t, s, got)
	}
}

func TestResolveNewScheduleRefusals(t *testing.T) {
	today := day("2027-02-28")
	both := lastDone(1, Days, "2027-02-20", "")
	both.AfterCompletion.FirstDue = day("2027-03-01")
	notADate := lastDone(1, Days, "", "")
	notADate.AfterCompletion.LastDone = Date{Year: 2027, Month: 2, Day: 30}
	for _, tc := range []struct {
		name  string
		in    Schedule
		field string
		why   Reason
	}{
		{"with first due", both, "afterCompletion.lastDone", LastDoneWithFirstDue},
		{"not a date", notADate, "afterCompletion.lastDone", LastDoneInvalid},
		{"today", lastDone(1, Days, "2027-02-28", ""), "afterCompletion.lastDone", LastDoneNotEarlier},
		{"tomorrow", lastDone(1, Days, "2027-03-01", ""), "afterCompletion.lastDone", LastDoneNotEarlier},
		{"due before today", lastDone(1, Days, "2027-02-26", ""), "afterCompletion.lastDone", LastDoneDuePast},
		{"bad interval", lastDone(0, Days, "2027-02-20", ""), "afterCompletion.interval.every", EveryOutOfRange},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, err := ResolveNewSchedule(tc.in, today)
			var v *ValidationError
			require.ErrorAs(t, err, &v)
			assert.Equal(t, tc.field, v.Field)
			assert.Equal(t, tc.why, v.Reason)
		})
	}

	t.Run("due beyond the last supported year", func(t *testing.T) {
		_, err := ResolveNewSchedule(lastDone(2, Days, "9999-12-30", ""), day("9999-12-31"))
		var v *ValidationError
		require.ErrorAs(t, err, &v)
		assert.Equal(t, LastDoneDueInvalid, v.Reason)
	})
	t.Run("end before the first due date", func(t *testing.T) {
		s, err := ResolveNewSchedule(lastDone(2, Days, "2027-02-27", "2027-02-28"), today)
		require.NoError(t, err)
		var v *ValidationError
		require.ErrorAs(t, s.Validate(), &v)
		assert.Equal(t, EndBeforeStart, v.Reason)
	})
	t.Run("an edit refuses lastDone", func(t *testing.T) {
		var v *ValidationError
		require.ErrorAs(t, lastDone(1, Days, "2027-02-20", "").Validate(), &v)
		assert.Equal(t, "afterCompletion.lastDone", v.Field)
		assert.Equal(t, LastDoneNewTaskOnly, v.Reason)
	})
}
