package schedule

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestProject(t *testing.T) {
	weekly := calInterval(1, Weeks, "2026-12-02")
	tests := []struct {
		name     string
		task     Task
		open     *Occurrence
		from, to string
		limit    int
		want     []Date
	}{
		{"calendar projects many", task(weekly, AutoDiscard), occ("2026-12-09"), "2026-12-06", "2027-01-06", 0,
			days("2026-12-09", "2026-12-16", "2026-12-23", "2026-12-30", "2027-01-06")},
		{"calendar with a limit", task(weekly, AutoDiscard), occ("2026-12-09"), "2026-12-06", "2027-01-06", 3,
			days("2026-12-09", "2026-12-16", "2026-12-23")},
		{"calendar completed early skips the closed date", task(weekly, AutoDiscard), occ("2026-12-16"), "2026-12-06", "2026-12-31", 0,
			days("2026-12-16", "2026-12-23", "2026-12-30")},
		{"calendar still open from earlier: future dates only in window", task(weekly, StaysUntilHandled), occ("2026-11-25"), "2026-12-06", "2026-12-20", 0,
			days("2026-12-09", "2026-12-16")},
		{"calendar window starting on a rule date", task(weekly, AutoDiscard), occ("2026-12-02"), "2026-12-16", "2026-12-23", 0,
			days("2026-12-16", "2026-12-23")},
		{"calendar respects the end date", task(withEnd(weekly, "2026-12-20"), AutoDiscard), occ("2026-12-09"), "2026-12-01", "2027-03-01", 0,
			days("2026-12-09", "2026-12-16")},
		{"calendar weekdays across the new year", task(calWeekdays(1, "2026-12-28", time.Monday, time.Friday), AutoDiscard), occ("2027-01-01"), "2026-12-29", "2027-01-12", 0,
			days("2027-01-01", "2027-01-04", "2027-01-08", "2027-01-11")},
		{"after completion only its known next date", task(afterDone(1, Weeks, "2026-12-09"), StaysUntilHandled), occ("2026-12-09"), "2026-12-06", "2027-03-01", 0,
			days("2026-12-09")},
		{"after completion next date outside the window", task(afterDone(1, Months, "2027-01-09"), StaysUntilHandled), occ("2027-01-09"), "2026-12-06", "2026-12-31", 0,
			nil},
		{"one-off deadline appears on its deadline", task(oneOff(Deadline, "2027-03-14"), StaysUntilHandled), occ("2027-03-14"), "2026-12-06", "2027-12-31", 0,
			days("2027-03-14")},
		{"undated one-off projects nothing", task(oneOff(NoDate, ""), StaysUntilHandled), &Occurrence{}, "2026-12-06", "2027-12-31", 0,
			nil},
		{"no open occurrence", task(weekly, AutoDiscard), nil, "2026-12-06", "2027-12-31", 0, nil},
		{"empty window", task(weekly, AutoDiscard), occ("2026-12-09"), "2026-12-10", "2026-12-09", 0, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := Project(tt.task, tt.open, day(tt.from), day(tt.to), tt.limit)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
		})
	}

	t.Run("paused projects nothing", func(t *testing.T) {
		tk := task(weekly, AutoDiscard)
		tk.Paused = true
		got, err := Project(tk, nil, day("2026-12-01"), day("2027-12-01"), 0)
		require.NoError(t, err)
		assert.Nil(t, got)
	})
	t.Run("invalid window", func(t *testing.T) {
		_, err := Project(task(weekly, AutoDiscard), occ("2026-12-09"), Date{}, day("2027-12-01"), 0)
		require.ErrorIs(t, err, ErrInvalidDate)
	})
}

func TestNowSection(t *testing.T) {
	today := day("2026-12-05")
	tests := []struct {
		name string
		s    Schedule
		due  string
		want Section
	}{
		{"undated one-off", oneOff(NoDate, ""), "", AnyTime},
		{"deadline not arrived", oneOff(Deadline, "2026-12-14"), "2026-12-14", AnyTime},
		{"deadline today", oneOff(Deadline, "2026-12-05"), "2026-12-05", Today},
		{"deadline passed", oneOff(Deadline, "2026-12-01"), "2026-12-01", StillOpen},
		{"scheduled day in the future", oneOff(ScheduledDay, "2026-12-14"), "2026-12-14", NotNow},
		{"scheduled day today", oneOff(ScheduledDay, "2026-12-05"), "2026-12-05", Today},
		{"calendar today", calInterval(1, Weeks, "2026-12-05"), "2026-12-05", Today},
		{"calendar from earlier", calInterval(1, Weeks, "2026-11-28"), "2026-11-28", StillOpen},
		{"calendar in the future", calInterval(1, Weeks, "2026-11-28"), "2026-12-12", NotNow},
		{"after completion from earlier", afterDone(1, Months, "2026-11-28"), "2026-11-28", StillOpen},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, NowSection(task(tt.s, StaysUntilHandled), occ(tt.due), today))
		})
	}
	t.Run("no open occurrence", func(t *testing.T) {
		assert.Equal(t, NotNow, NowSection(task(oneOff(NoDate, ""), StaysUntilHandled), nil, today))
	})
}
