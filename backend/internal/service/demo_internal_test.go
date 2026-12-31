package service

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// Whatever the day of the reset, every task of the demo can be made, nothing
// in it is late, and something is to do that day.
func TestTheDemoLooksLivedInOnEveryDay(t *testing.T) {
	t.Parallel()
	day, err := schedule.NewDate(2027, 1, 1)
	require.NoError(t, err)
	for range 4*365 + 1 {
		today := 0
		for _, task := range demoTasks(day) {
			turns, err := task.turns(day)
			require.NoError(t, err, "%s: %s", day, task.title)
			require.Len(t, task.by, len(task.done), task.title)
			last := turns[len(turns)-1]
			if !last.open {
				continue
			}
			assert.False(t, !last.due.IsZero() && last.due.Before(day), "%s: %s is late", day, task.title)
			if last.due == day {
				today++
			}
		}
		assert.GreaterOrEqual(t, today, 3, day.String())
		day = day.AddDays(1)
	}
}

func TestTheDemoHasEveryKindOfTask(t *testing.T) {
	t.Parallel()
	day, err := schedule.NewDate(2027, 5, 12)
	require.NoError(t, err)
	kinds := map[any]bool{}
	var steps, manyPlaces, items, assigned, unassigned, paused, timed bool
	for _, task := range demoTasks(day) {
		kinds[task.schedule.Kind], kinds[task.schedule.OneOff.Mode], kinds[task.schedule.Calendar.Pattern] = true, true, true
		steps, items, paused, timed = steps || len(task.steps) > 0, items || len(task.items) > 0, paused || task.paused, timed || task.at != ""
		manyPlaces, assigned, unassigned = manyPlaces || len(task.places) > 1, assigned || task.who != nobody, unassigned || task.who == nobody
	}
	for _, kind := range []any{
		schedule.OneOffKind, schedule.AfterCompletionKind, schedule.CalendarKind, schedule.ScheduledDay, schedule.Deadline, schedule.NoDate,
		schedule.EveryInterval, schedule.ChosenWeekdays, schedule.DayOfMonth, schedule.NthWeekday,
	} {
		assert.True(t, kinds[kind], "%T %v", kind, kind)
	}
	for name, has := range map[string]bool{
		"steps": steps, "several places": manyPlaces, "items": items, "assigned": assigned, "unassigned": unassigned, "paused": paused, "a time": timed,
	} {
		assert.True(t, has, name)
	}
}
