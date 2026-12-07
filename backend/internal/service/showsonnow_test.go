package service_test

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// A saved task says from which day it shows on Now when that is later than
// today, for every kind of task, and says nothing when it is on Now today
// in any section (a deadline still ahead is under Any time).
func TestASavedTaskSaysFromWhichDayItShowsOnNow(t *testing.T) {
	f, ctx := newTasksFixture(t) // Sunday 6 December in Auckland
	var none schedule.Date
	for name, c := range map[string]struct {
		sch  schedule.Schedule
		want schedule.Date
	}{
		"no date":                      {noDate(), none},
		"on today":                     {onDay(6), none},
		"on a later day":               {onDay(12), day(12)},
		"a deadline ahead":             {byDeadline(12), none},
		"a deadline today":             {byDeadline(6), none},
		"after completion, today":      {every(1, schedule.Weeks, 6), none},
		"after completion, later":      {every(1, schedule.Weeks, 9), day(9)},
		"on the calendar, today":       {daily(), none},
		"on the calendar, on Thursday": {weekly(time.Thursday), day(10)},
	} {
		saved, err := f.svc.Create(ctx, service.TaskInput{Title: name, Schedule: c.sch})
		require.NoError(t, err, name)
		assert.Equal(t, c.want, saved.ShowsOnNowFrom, name)
		assert.Equal(t, c.sch, saved.Schedule, name)
	}

	// An edit says it from what the edit left the task with.
	task := f.create(t, ctx, "Water the plants", onDay(6))
	saved, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Water the plants", Schedule: onDay(20)})
	require.NoError(t, err)
	assert.Equal(t, day(20), saved.ShowsOnNowFrom, "moved to a later day")
	saved, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Water the ferns", Schedule: onDay(20)})
	require.NoError(t, err)
	assert.Equal(t, day(20), saved.ShowsOnNowFrom, "the occurrence kept")
	saved, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Water the ferns", Schedule: onDay(6)})
	require.NoError(t, err)
	assert.Equal(t, none, saved.ShowsOnNowFrom, "back on today")

	// An occurrence left from an earlier day is on Now (Still open).
	late := f.create(t, ctx, "Change the filter", every(1, schedule.Months, 6))
	f.toDay(9)
	saved, err = f.svc.Update(ctx, late.ID, service.TaskInput{Title: "Change the AC filter", Schedule: every(1, schedule.Months, 6)})
	require.NoError(t, err)
	assert.Equal(t, none, saved.ShowsOnNowFrom)

	// Nothing open: nothing to say.
	done := f.create(t, ctx, "Post the letter", onDay(9))
	_, err = f.svc.Complete(ctx, f.openOf(t, ctx, done.ID).ID)
	require.NoError(t, err)
	saved, err = f.svc.Update(ctx, done.ID, service.TaskInput{Title: "Post the letters", Schedule: onDay(9)})
	require.NoError(t, err)
	assert.Equal(t, none, saved.ShowsOnNowFrom, "done: nothing open")
}
