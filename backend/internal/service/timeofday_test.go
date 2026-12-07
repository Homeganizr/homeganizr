package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func at(s string) *string { return &s }

// createAt creates a task with a time of day ("" for none), one second
// after the previous task.
func (f tasksFixture) createAt(t *testing.T, ctx context.Context, title string, s schedule.Schedule, timeOfDay string) store.Task {
	t.Helper()
	f.clock.Advance(time.Second)
	in := service.TaskInput{Title: title, Schedule: s}
	if timeOfDay != "" {
		in.TimeOfDay = at(timeOfDay)
	}
	task, err := f.svc.Create(ctx, in)
	require.NoError(t, err)
	return task.Task
}

// Within a date, the tasks with a time come first, the earliest first, then
// those without one in the order they were created; equal times go to the
// older task. The date still decides the section and the order across
// dates.
func TestNowOrderWithTimesOfDay(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.createAt(t, ctx, "8th, no time, old", onDay(8), "")
	f.createAt(t, ctx, "8th, 18:00", onDay(8), "18:00")
	f.createAt(t, ctx, "8th, 08:00, old", byDeadline(8), "08:00")
	f.createAt(t, ctx, "8th, 08:00, new", onDay(8), "08:00")
	f.createAt(t, ctx, "8th, no time, new", onDay(8), "")
	f.createAt(t, ctx, "8th, 00:00", onDay(8), "00:00")
	f.createAt(t, ctx, "7th, 23:00", onDay(7), "23:00")
	f.createAt(t, ctx, "7th, no time", byDeadline(7), "")
	f.createAt(t, ctx, "6th, 23:59", onDay(6), "23:59")
	f.createAt(t, ctx, "by 12, 09:00", byDeadline(12), "09:00")
	f.createAt(t, ctx, "by 12, no time", byDeadline(12), "")
	f.createAt(t, ctx, "by 12, 07:00", byDeadline(12), "07:00")
	f.createAt(t, ctx, "by 10, 22:00", byDeadline(10), "22:00")
	f.createAt(t, ctx, "whenever, old", noDate(), "")
	f.createAt(t, ctx, "whenever, new", noDate(), "")

	f.toDay(8)
	now := f.now(t, ctx)
	assert.Equal(t, []string{"8th, 00:00", "8th, 08:00, old", "8th, 08:00, new", "8th, 18:00", "8th, no time, old", "8th, no time, new"},
		titles(now.DueToday))
	assert.Equal(t, []string{"6th, 23:59", "7th, 23:00", "7th, no time"}, titles(now.StillOpen),
		"the earliest date first, then by time within a date")
	assert.Equal(t, []string{"by 10, 22:00", "by 12, 07:00", "by 12, 09:00", "by 12, no time", "whenever, old", "whenever, new"},
		titles(now.AnyTime))
	assert.Equal(t, "18:00", now.DueToday[3].Task.TimeOfDay.String(), "Now carries each task's time")
}

// A time already past, or still to come, changes nothing but the order: the
// task stays in Today all day, and leaves for Still open only when the day
// ends.
func TestATimeThatHasPassedIsStillToday(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.createAt(t, ctx, "early", onDay(7), "06:00")
	f.createAt(t, ctx, "late", onDay(7), "23:59")
	// 22:00 on the 7th in Auckland (UTC+13).
	f.clock.t = time.Date(2026, 12, 7, 9, 0, 0, 0, time.UTC)
	now := f.now(t, ctx)
	assert.Equal(t, []string{"early", "late"}, titles(now.DueToday))
	assert.Empty(t, now.StillOpen)
	// Just after midnight.
	f.clock.t = time.Date(2026, 12, 7, 11, 1, 0, 0, time.UTC)
	now = f.now(t, ctx)
	assert.Empty(t, now.DueToday)
	assert.Equal(t, []string{"early", "late"}, titles(now.StillOpen))
}

// On the day the household's clocks jump forward (Auckland, 27 September
// 2026, 02:00 to 03:00), times the jump skips are due when it happens,
// together with 03:00: the time as given decides between them, then the
// older task.
func TestNowOrderOnTheDayTheClocksJump(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.clock.t = time.Date(2026, 9, 26, 10, 0, 0, 0, time.UTC) // 22:00 on the 26th, before the jump
	sept27 := schedule.Date{Year: 2026, Month: time.September, Day: 27}
	on27 := schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: sept27}}
	f.createAt(t, ctx, "03:00", on27, "03:00")
	f.createAt(t, ctx, "02:30", on27, "02:30")
	f.createAt(t, ctx, "02:15, old", on27, "02:15")
	f.createAt(t, ctx, "01:59", on27, "01:59")
	f.createAt(t, ctx, "02:15, new", on27, "02:15")
	f.createAt(t, ctx, "none", on27, "")
	f.clock.t = time.Date(2026, 9, 27, 0, 0, 0, 0, time.UTC) // noon on the 27th
	now := f.now(t, ctx)
	assert.Equal(t, sept27, now.Today)
	assert.Equal(t, []string{"01:59", "02:15, old", "02:15, new", "02:30", "03:00", "none"}, titles(now.DueToday))
}

// Changing only a task's time is not a change of schedule: its open
// occurrence is kept, its date is not checked again, and a time already past
// is accepted. An edit that leaves the time out removes it.
func TestChangingOnlyTheTimeKeepsTheOccurrence(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "Bins", onDay(6))
	before := f.openOf(t, ctx, task.ID)
	f.clock.Advance(3 * 24 * time.Hour) // the 6th has passed

	saved, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Bins", Schedule: onDay(6), TimeOfDay: at("07:00")})
	require.NoError(t, err)
	assert.Equal(t, "07:00", saved.TimeOfDay.String())
	assert.Equal(t, before, f.openOf(t, ctx, task.ID), "the same occurrence, untouched")
	assert.Len(t, f.repo.occurrences, 1, "nothing superseded")
	assert.Equal(t, "07:00", f.repo.tasks[task.ID].TimeOfDay.String())

	saved, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Bins", Schedule: onDay(6)})
	require.NoError(t, err)
	assert.True(t, saved.TimeOfDay.IsZero(), "left out, the time is removed")
	assert.Equal(t, before, f.openOf(t, ctx, task.ID))

	// Today's task given a time that has passed today keeps it too.
	today := f.create(t, ctx, "Today", onDay(9))
	kept := f.openOf(t, ctx, today.ID)
	_, err = f.svc.Update(ctx, today.ID, service.TaskInput{Title: "Today", Schedule: onDay(9), TimeOfDay: at("00:01")})
	require.NoError(t, err)
	assert.Equal(t, kept, f.openOf(t, ctx, today.ID))
	assert.Empty(t, f.logs.Find("task updated")[2].Str("occurrence_id"), "no occurrence was opened")
}

// Every occurrence of a repeating task has the task's time: completing it,
// early or late, never changes it.
func TestARepeatingTaskKeepsItsTime(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.createAt(t, ctx, "Filter", every(1, schedule.Weeks, 6), "19:30")
	f.toDay(8)
	next := f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID)
	assert.Equal(t, day(15), next)
	f.toDay(15)
	now := f.now(t, ctx)
	require.Len(t, now.DueToday, 1)
	assert.Equal(t, "19:30", now.DueToday[0].Task.TimeOfDay.String())
}

// A time that is not HH:MM is refused, and so is any time on a one-off task
// with no date; nothing is saved.
func TestTimeOfDayRefusals(t *testing.T) {
	f, ctx := newTasksFixture(t)
	for _, bad := range []string{"", "8:00", "08:00:00", "24:00", "noon"} {
		_, err := f.svc.Create(ctx, service.TaskInput{Title: "t", Schedule: onDay(6), TimeOfDay: at(bad)})
		require.ErrorIs(t, err, service.ErrInvalidTimeOfDay, "%q", bad)
	}
	_, err := f.svc.Create(ctx, service.TaskInput{Title: "t", Schedule: noDate(), TimeOfDay: at("08:00")})
	require.ErrorIs(t, err, service.ErrTimeOfDayUndated)
	assert.Empty(t, f.repo.tasks, "nothing was saved")

	task := f.createAt(t, ctx, "t", byDeadline(9), "08:00")
	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: noDate(), TimeOfDay: at("08:00")})
	require.ErrorIs(t, err, service.ErrTimeOfDayUndated, "made dateless, it cannot keep a time")
	saved, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: noDate()})
	require.NoError(t, err, "made dateless without a time")
	assert.True(t, saved.TimeOfDay.IsZero())
}

// The preview's sentence gives the time in the member's time format: the
// one they chose, or their language's.
func TestSchedulePreviewWithATime(t *testing.T) {
	svc, ctx := previewIn(t, "UTC")
	saturday := onDaySchedule(t, "2026-12-12")
	got, err := svc.Preview(ctx, saturday, at("08:00"))
	require.NoError(t, err)
	assert.Equal(t, "Once, on Saturday 12 December 2026, at 8:00 AM.", got.Sentence, "English: 12-hour")
	assert.Equal(t, []schedule.Date{date(t, "2026-12-12")}, got.NextDates, "the time changes no date")

	id, _ := auth.From(ctx)
	id.TimeFormat = "h24"
	got, err = svc.Preview(auth.With(ctx, id), saturday, at("08:00"))
	require.NoError(t, err)
	assert.Equal(t, "Once, on Saturday 12 December 2026, at 08:00.", got.Sentence, "chosen: 24-hour")

	_, err = svc.Preview(ctx, saturday, at("8 AM"))
	require.ErrorIs(t, err, service.ErrInvalidTimeOfDay)
	_, err = svc.Preview(ctx, schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}, at("08:00"))
	require.ErrorIs(t, err, service.ErrTimeOfDayUndated)
}

func onDaySchedule(t *testing.T, d string) schedule.Schedule {
	t.Helper()
	return schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: date(t, d)}}
}

// The time format in effect: the member's choice, else their language's.
func TestEffectiveTimeFormat(t *testing.T) {
	assert.Equal(t, i18n.H12, service.EffectiveTimeFormat(store.Member{Language: "en"}))
	assert.Equal(t, i18n.H24, service.EffectiveTimeFormat(store.Member{Language: "fr"}))
	assert.Equal(t, i18n.H24, service.EffectiveTimeFormat(store.Member{Language: "es"}))
	assert.Equal(t, i18n.H24, service.EffectiveTimeFormat(store.Member{Language: "en", TimeFormat: "h24"}))
	assert.Equal(t, i18n.H12, service.EffectiveTimeFormat(store.Member{Language: "fr", TimeFormat: "h12"}))
}
