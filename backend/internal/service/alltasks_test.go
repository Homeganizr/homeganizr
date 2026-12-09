package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The fixture's household is in Auckland, where it is Sunday 6 December
// 2026.

func TestPausingATask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	plants := f.create(t, ctx, "Plants", every(1, schedule.Days, 6))
	bins := f.createWith(t, ctx, service.TaskInput{Title: "Bins", Schedule: daily(), Policy: schedule.AutoDiscard})
	occ := f.openOf(t, ctx, plants.ID)
	published := len(f.pub.msgs)

	saved, err := f.svc.Pause(ctx, plants.ID)
	require.NoError(t, err)
	assert.True(t, saved.Paused)
	assert.True(t, saved.ShowsOnNowFrom.IsZero())
	closed := f.repo.occurrences[occ.ID]
	assert.Equal(t, schedule.Discarded, closed.State, "what was open is closed silently")
	assert.Equal(t, &f.member, closed.ActedBy, "by the member who paused it")
	assert.Equal(t, day(6), closed.ActedOn)
	_, err = memOccurrences{f.repo}.GetOpen(ctx, plants.ID)
	require.ErrorIs(t, err, store.ErrNotFound, "nothing is open")

	require.Len(t, f.pub.msgs, published+1)
	assert.Equal(t, events.TypeTasksChanged, f.pub.msgs[published].Type)
	line := f.logs.One("task paused")
	assert.Equal(t, plants.ID.String(), line.Str(observability.KeyTaskID))
	assert.Equal(t, occ.ID.String(), line.Str(observability.KeyOccurrenceID))
	assert.NotContains(t, f.logs.Text(), "Plants")

	got, err := f.svc.Get(ctx, plants.ID)
	require.NoError(t, err)
	assert.True(t, got.Paused, "reading the task says it is paused")

	_, err = f.svc.Pause(ctx, plants.ID)
	require.NoError(t, err, "pausing twice is accepted")
	assert.Len(t, f.pub.msgs, published+1, "and changes nothing")
	assert.Len(t, f.logs.Find("task paused"), 1)

	_, err = f.svc.Pause(ctx, bins.ID)
	require.NoError(t, err)
	assert.NotContains(t, titles(f.now(t, ctx).DueToday), "Plants")
	assert.Empty(t, f.upcoming(t, ctx).Days, "neither paused task is coming")

	// Days pass: a paused task is not expired, superseded or rolled forward.
	f.toDay(12)
	assert.Empty(t, titles(f.now(t, ctx).DueToday))
	assert.Empty(t, f.upcoming(t, ctx).Days)
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Discarded}, f.statesOf(plants.ID))
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Discarded}, f.statesOf(bins.ID))
}

// A task left open from earlier days is brought up to date before the pause
// closes what is left, as the job would have.
func TestPausingAnOverdueTask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	bins := f.createWith(t, ctx, service.TaskInput{Title: "Bins", Schedule: daily(), Policy: schedule.AutoDiscard})
	f.toDay(9)
	_, err := f.svc.Pause(ctx, bins.ID)
	require.NoError(t, err)
	states := f.statesOf(bins.ID)
	assert.Equal(t, schedule.Expired, states[day(6)])
	assert.Equal(t, schedule.Discarded, states[day(9)], "today's is closed by the pause")
	for _, o := range f.repo.occurrences {
		if o.TaskID == bins.ID && o.Due == day(9) {
			assert.Equal(t, &f.member, o.ActedBy)
		}
	}
}

func TestOnlyARepeatingTaskIsPausedOrResumed(t *testing.T) {
	f, ctx := newTasksFixture(t)
	once := f.create(t, ctx, "once", noDate())
	_, err := f.svc.Pause(ctx, once.ID)
	require.ErrorIs(t, err, service.ErrTaskNotRepeating)
	_, err = f.svc.Resume(ctx, once.ID)
	require.ErrorIs(t, err, service.ErrTaskNotRepeating)
	assert.Equal(t, schedule.Open, f.openOf(t, ctx, once.ID).State, "nothing changed")

	_, err = f.svc.Pause(ctx, uuid.UUID{1})
	require.ErrorIs(t, err, service.ErrTaskNotFound)
	_, err = f.svc.Resume(ctx, uuid.UUID{1})
	require.ErrorIs(t, err, service.ErrTaskNotFound)
}

func TestResumingATask(t *testing.T) {
	t.Run("after completion: due today", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		task := f.create(t, ctx, "Filter", every(2, schedule.Weeks, 6))
		_, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
		f.toDay(9)
		saved, err := f.svc.Resume(ctx, task.ID)
		require.NoError(t, err)
		assert.False(t, saved.Paused)
		open := f.openOf(t, ctx, task.ID)
		assert.Equal(t, day(9), open.Due)
		assert.True(t, saved.ShowsOnNowFrom.IsZero(), "it is on Now at once")
		assert.Contains(t, titles(f.now(t, ctx).DueToday), "Filter")
		line := f.logs.One("task resumed")
		assert.Equal(t, task.ID.String(), line.Str(observability.KeyTaskID))
		assert.Equal(t, open.ID.String(), line.Str(observability.KeyOccurrenceID))

		published := len(f.pub.msgs)
		again, err := f.svc.Resume(ctx, task.ID)
		require.NoError(t, err, "resuming a running task is accepted")
		assert.False(t, again.Paused)
		assert.Len(t, f.pub.msgs, published, "and changes nothing")
		assert.Equal(t, open.ID, f.openOf(t, ctx, task.ID).ID)
	})

	t.Run("calendar: the next date of its rule", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		task := f.create(t, ctx, "Bins", weekly(time.Monday, time.Thursday))
		_, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
		f.toDay(8) // a Tuesday
		saved, err := f.svc.Resume(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, day(10), f.openOf(t, ctx, task.ID).Due)
		assert.Equal(t, day(10), saved.ShowsOnNowFrom)
	})

	t.Run("calendar: not before its counted-from date", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		s := weekly(time.Monday)
		s.Calendar.From = day(14)
		task := f.create(t, ctx, "Bins", s)
		_, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
		_, err = f.svc.Resume(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, day(14), f.openOf(t, ctx, task.ID).Due)
	})

	t.Run("ended", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		task := f.create(t, ctx, "Bins", dailyUntil(day(8)))
		_, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
		f.toDay(9)
		published := len(f.pub.msgs)
		_, err = f.svc.Resume(ctx, task.ID)
		require.ErrorIs(t, err, service.ErrTaskEnded)
		got, err := f.svc.Get(ctx, task.ID)
		require.NoError(t, err)
		assert.True(t, got.Paused, "it stays paused")
		_, err = memOccurrences{f.repo}.GetOpen(ctx, task.ID)
		require.ErrorIs(t, err, store.ErrNotFound)
		assert.Len(t, f.pub.msgs, published)

		// Given a later end date, it picks up again.
		_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Bins", Schedule: dailyUntil(day(20))})
		require.NoError(t, err)
		_, err = f.svc.Resume(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, day(9), f.openOf(t, ctx, task.ID).Due)
	})
}

func TestTheCeilingsOnPausedAndRunningTasks(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "t", every(1, schedule.Days, 6))

	f.repo.extraPaused = service.MaxPausedTasks
	_, err := f.svc.Pause(ctx, task.ID)
	require.ErrorIs(t, err, service.ErrTooManyPaused)
	assert.Equal(t, schedule.Open, f.openOf(t, ctx, task.ID).State, "nothing changed")
	f.repo.extraPaused = service.MaxPausedTasks - 1
	_, err = f.svc.Pause(ctx, task.ID)
	require.NoError(t, err, "up to the ceiling")
	f.repo.extraPaused = 0

	f.repo.extraOpen = service.MaxOpenTasks
	_, err = f.svc.Resume(ctx, task.ID)
	require.ErrorIs(t, err, service.ErrTooManyTasks, "a resumed task has something to do")
	got, err := f.svc.Get(ctx, task.ID)
	require.NoError(t, err)
	assert.True(t, got.Paused)
	f.repo.extraOpen = service.MaxOpenTasks - 1
	_, err = f.svc.Resume(ctx, task.ID)
	require.NoError(t, err)
}

func TestEditingAPausedTask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "Filter", every(1, schedule.Weeks, 6))
	_, err := f.svc.Pause(ctx, task.ID)
	require.NoError(t, err)

	saved, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Water filter", Schedule: every(2, schedule.Weeks, 20)})
	require.NoError(t, err)
	assert.True(t, saved.Paused, "an edit keeps it paused")
	assert.True(t, saved.ShowsOnNowFrom.IsZero())
	_, err = memOccurrences{f.repo}.GetOpen(ctx, task.ID)
	require.ErrorIs(t, err, store.ErrNotFound, "and opens nothing")

	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Filter", Schedule: noDate()})
	var invalid *schedule.ValidationError
	require.ErrorAs(t, err, &invalid, "a paused task cannot become a one-off")

	// The preview shows the dates as if it were resumed today.
	svc := service.NewScheduleService(f.clock.Now, oneHousehold{timeZone: "Pacific/Auckland"}, lockedTx{&f.repo.mu},
		service.NewMemberLimiter(60, 100, f.clock.Now)).WithTasks(f.repo, memOccurrences{f.repo})
	f.toDay(9)
	preview, err := svc.PreviewEdit(ctx, task.ID, every(2, schedule.Weeks, 20), 0, nil)
	require.NoError(t, err)
	assert.Equal(t, []schedule.Date{day(9), day(23), jan(6)}, preview.NextDates,
		"due on the day it is resumed, its first due date notwithstanding")
}

func TestDeletingATask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	once := f.create(t, ctx, "once", noDate())
	repeating := f.create(t, ctx, "repeating", every(1, schedule.Days, 6))
	paused := f.create(t, ctx, "paused", every(1, schedule.Days, 6))
	_, err := f.svc.Pause(ctx, paused.ID)
	require.NoError(t, err)
	occ := f.openOf(t, ctx, once.ID)
	published := len(f.pub.msgs)

	require.NoError(t, f.svc.Delete(ctx, once.ID))
	assert.Equal(t, schedule.Discarded, f.repo.occurrences[occ.ID].State, "what was open is closed silently")
	assert.Equal(t, &f.member, f.repo.occurrences[occ.ID].ActedBy)
	assert.Equal(t, f.member, f.repo.removed[once.ID], "who deleted it is kept")
	require.Len(t, f.pub.msgs, published+1)
	line := f.logs.One("task deleted")
	assert.Equal(t, once.ID.String(), line.Str(observability.KeyTaskID))
	assert.Equal(t, occ.ID.String(), line.Str(observability.KeyOccurrenceID))

	require.NoError(t, f.svc.Delete(ctx, repeating.ID))
	require.NoError(t, f.svc.Delete(ctx, paused.ID), "a paused task is deleted too")

	for _, task := range []store.Task{once, repeating, paused} {
		_, err = f.svc.Get(ctx, task.ID)
		require.ErrorIs(t, err, service.ErrTaskNotFound)
		_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "x", Schedule: noDate()})
		require.ErrorIs(t, err, service.ErrTaskNotFound)
		require.ErrorIs(t, f.svc.Delete(ctx, task.ID), service.ErrTaskNotFound)
	}
	_, err = f.svc.Pause(ctx, repeating.ID)
	require.ErrorIs(t, err, service.ErrTaskNotFound)
	_, err = f.svc.Resume(ctx, paused.ID)
	require.ErrorIs(t, err, service.ErrTaskNotFound)
	_, err = f.svc.Complete(ctx, occ.ID)
	require.ErrorIs(t, err, service.ErrOccurrenceNotFound, "its occurrences are as gone")
	require.ErrorIs(t, f.svc.Undo(ctx, occ.ID), service.ErrCannotUndo)

	assert.Empty(t, f.now(t, ctx).AnyTime)
	assert.Empty(t, f.now(t, ctx).DueToday)
	list, err := f.svc.ListTasks(ctx)
	require.NoError(t, err)
	assert.Empty(t, list.Running)
	assert.Empty(t, list.Paused)
	assert.Len(t, f.repo.tasks, 3, "the rows are kept")
}

func TestUndoIsRefusedAfterAPauseOrADelete(t *testing.T) {
	for name, change := range map[string]func(ctx context.Context, f tasksFixture, task store.Task) error{
		"pause": func(ctx context.Context, f tasksFixture, task store.Task) error {
			_, err := f.svc.Pause(ctx, task.ID)
			return err
		},
		"delete": func(ctx context.Context, f tasksFixture, task store.Task) error { return f.svc.Delete(ctx, task.ID) },
	} {
		t.Run(name, func(t *testing.T) {
			f, ctx := newTasksFixture(t)
			task := f.create(t, ctx, "t", every(1, schedule.Days, 6))
			first := f.openOf(t, ctx, task.ID)
			f.complete(t, ctx, first.ID)
			require.NoError(t, change(ctx, f, task))
			require.ErrorIs(t, f.svc.Undo(ctx, first.ID), service.ErrCannotUndo)
			assert.Equal(t, schedule.Done, f.repo.occurrences[first.ID].State)
		})
	}
}

func TestListingTheTasks(t *testing.T) {
	f, ctx := newTasksFixture(t)
	stale := f.create(t, ctx, "stale", onDay(6))
	today := f.create(t, ctx, "today", onDay(8))
	later := f.create(t, ctx, "later", onDay(12))
	dl := f.create(t, ctx, "deadline", byDeadline(10))
	sameDay := f.create(t, ctx, "same day", every(1, schedule.Weeks, 10))
	anyTime := f.create(t, ctx, "any time", noDate())
	done := f.create(t, ctx, "done", onDay(6))
	gone := f.create(t, ctx, "gone", noDate())
	for _, title := range []string{"zebra", "Éclair", "apple"} {
		task := f.create(t, ctx, title, every(1, schedule.Weeks, 6))
		_, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
	}
	f.complete(t, ctx, f.openOf(t, ctx, done.ID).ID)
	require.NoError(t, f.svc.Delete(ctx, gone.ID))
	f.toDay(8)

	list, err := f.svc.ListTasks(ctx)
	require.NoError(t, err)
	assert.Equal(t, day(8), list.Today)
	type row struct {
		title string
		next  service.Next
		date  schedule.Date
	}
	rows := make([]row, len(list.Running))
	for i, r := range list.Running {
		rows[i] = row{r.Task.Title, r.Next, r.Date}
	}
	assert.Equal(t, []row{
		{today.Title, service.NextToday, schedule.Date{}},
		{stale.Title, service.NextOnListNow, schedule.Date{}},
		{dl.Title, service.NextDeadline, day(10)},
		{sameDay.Title, service.NextDate, day(10)},
		{later.Title, service.NextDate, day(12)},
		{anyTime.Title, service.NextAnyTime, schedule.Date{}},
	}, rows)

	paused := make([]string, len(list.Paused))
	for i, p := range list.Paused {
		paused[i] = p.Task.Title
		assert.True(t, p.Task.Paused)
	}
	assert.Equal(t, []string{"apple", "Éclair", "zebra"}, paused, "by title, ignoring case and accents")
}

// A finished repeating task (nothing open once brought up to date) is not
// paused: no list shows it, and a pause would bring it back under Paused.
func TestAFinishedTaskIsNotPaused(t *testing.T) {
	refused := func(t *testing.T, f tasksFixture, ctx context.Context, task store.Task) {
		t.Helper()
		published := len(f.pub.msgs)
		_, err := f.svc.Pause(ctx, task.ID)
		require.ErrorIs(t, err, service.ErrTaskEnded)
		got, err := f.svc.Get(ctx, task.ID)
		require.NoError(t, err)
		assert.False(t, got.Paused, "nothing changed")
		assert.Len(t, f.pub.msgs, published, "a refusal publishes nothing")
		assert.Empty(t, f.logs.Find("task paused"))
		list, err := f.svc.ListTasks(ctx)
		require.NoError(t, err)
		assert.Empty(t, list.Running)
		assert.Empty(t, list.Paused, "a finished task stays out of the list")
	}

	t.Run("past its end date", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		task := f.createWith(t, ctx, service.TaskInput{Title: "Bins", Schedule: dailyUntil(day(8)), Policy: schedule.AutoDiscard})
		f.toDay(10)
		refused(t, f, ctx, task)
	})
	t.Run("its last occurrence done", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		task := f.create(t, ctx, "Filter", until(every(1, schedule.Weeks, 6), 10))
		assert.True(t, f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID).IsZero(), "nothing follows")
		refused(t, f, ctx, task)
	})
	t.Run("paused before it ended: pausing again is still accepted", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		task := f.createWith(t, ctx, service.TaskInput{Title: "Bins", Schedule: dailyUntil(day(8)), Policy: schedule.AutoDiscard})
		_, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
		f.toDay(10)
		published := len(f.pub.msgs)
		saved, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
		assert.True(t, saved.Paused)
		assert.Len(t, f.pub.msgs, published, "and changes nothing")
	})
}

// Pause, Resume and Delete take the household's tasks lock (the paused and
// open counts are read under it), and are busy when it cannot be had.
func TestPausingResumingAndDeletingTakeTheHouseholdsLock(t *testing.T) {
	f, ctx := newTasksFixture(t)
	a := f.create(t, ctx, "a", every(1, schedule.Days, 6))
	b := f.create(t, ctx, "b", every(1, schedule.Days, 6))

	locks := f.repo.locked
	_, err := f.svc.Pause(ctx, a.ID)
	require.NoError(t, err)
	assert.Equal(t, locks+1, f.repo.locked, "pause")
	_, err = f.svc.Resume(ctx, a.ID)
	require.NoError(t, err)
	assert.Equal(t, locks+2, f.repo.locked, "resume")
	_, err = f.svc.Pause(ctx, b.ID)
	require.NoError(t, err)
	locks = f.repo.locked
	require.NoError(t, f.svc.Delete(ctx, b.ID))
	assert.Equal(t, locks+1, f.repo.locked, "delete")

	paused := f.create(t, ctx, "paused", every(1, schedule.Days, 6))
	_, err = f.svc.Pause(ctx, paused.ID)
	require.NoError(t, err)
	published := len(f.pub.msgs)
	f.repo.lockErr = store.ErrTasksBusy
	_, err = f.svc.Pause(ctx, a.ID)
	require.ErrorIs(t, err, service.ErrTasksBusy)
	_, err = f.svc.Resume(ctx, paused.ID)
	require.ErrorIs(t, err, service.ErrTasksBusy)
	require.ErrorIs(t, f.svc.Delete(ctx, a.ID), service.ErrTasksBusy)
	f.repo.lockErr = nil

	assert.Len(t, f.pub.msgs, published, "nothing changed")
	got, err := f.svc.Get(ctx, a.ID)
	require.NoError(t, err)
	assert.False(t, got.Paused)
	assert.Equal(t, schedule.Open, f.openOf(t, ctx, a.ID).State)
	got, err = f.svc.Get(ctx, paused.ID)
	require.NoError(t, err)
	assert.True(t, got.Paused)
}

// spiedTasks and spiedOccurrences note the snapshot each list is read in.
type spiedTasks struct {
	*memTasks
	seen *[]int64
}

func (s spiedTasks) ListPaused(ctx context.Context) ([]store.ListedTask, error) {
	*s.seen = append(*s.seen, snapshotOf(ctx))
	return s.memTasks.ListPaused(ctx)
}

type spiedOccurrences struct {
	memOccurrences
	seen *[]int64
}

func (s spiedOccurrences) ListOpen(ctx context.Context) ([]store.NowOccurrence, error) {
	*s.seen = append(*s.seen, snapshotOf(ctx))
	return s.memOccurrences.ListOpen(ctx)
}

// The running and the paused tasks are read in one snapshot, so that a task
// paused or resumed meanwhile is in exactly one list.
func TestTheListOfTasksIsReadAtOneMoment(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.create(t, ctx, "running", every(1, schedule.Days, 6))
	paused := f.create(t, ctx, "paused", every(1, schedule.Days, 6))
	_, err := f.svc.Pause(ctx, paused.ID)
	require.NoError(t, err)

	var open, pausedSeen []int64
	f.svc.Tasks = spiedTasks{f.repo, &pausedSeen}
	f.svc.Occurrences = spiedOccurrences{memOccurrences{f.repo}, &open}
	list, err := f.svc.ListTasks(ctx)
	require.NoError(t, err)
	require.Len(t, list.Running, 1)
	require.Len(t, list.Paused, 1)

	require.Len(t, open, 1, "nothing was due: one read")
	require.Len(t, pausedSeen, 1)
	assert.NotZero(t, open[0], "read in a snapshot")
	assert.Equal(t, open[0], pausedSeen[0], "both in the same one")
}
