package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// every is a task that repeats every n units after completion, first due on
// the given day of December 2026, with no end date.
func every(n int, unit schedule.Unit, first int) schedule.Schedule {
	return schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
		Interval: schedule.Interval{Every: n, Unit: unit}, FirstDue: day(first),
	}}
}

// until is s with an end date on the given day of December 2026.
func until(s schedule.Schedule, end int) schedule.Schedule {
	s.AfterCompletion.End = day(end)
	return s
}

// toDay moves the clock to noon of the given day of December 2026 in the
// household (Pacific/Auckland, 13 hours ahead of UTC in December).
func (f tasksFixture) toDay(d int) {
	f.clock.t = time.Date(2026, 12, d, 12, 0, 0, 0, time.UTC).Add(-13 * time.Hour)
}

func (f tasksFixture) complete(t *testing.T, ctx context.Context, occ uuid.UUID) schedule.Date {
	t.Helper()
	next, err := f.svc.Complete(ctx, occ)
	require.NoError(t, err)
	return next.Date
}

func (f tasksFixture) openCount(t *testing.T, ctx context.Context) int {
	t.Helper()
	n, err := f.repo.CountOpen(ctx)
	require.NoError(t, err)
	return n
}

func TestCreatingARepeatingTask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	today := f.create(t, ctx, "today", every(1, schedule.Months, 6))
	later := f.create(t, ctx, "later", until(every(2, schedule.Weeks, 9), 31))
	assert.Equal(t, until(every(2, schedule.Weeks, 9), 31), later.Schedule)
	assert.Equal(t, day(6), f.openOf(t, ctx, today.ID).Due, "first due on its first due date")
	assert.Equal(t, day(9), f.openOf(t, ctx, later.ID).Due)

	// On its date it is in Today, afterwards in Still open, never before, and
	// never under Any time.
	now := f.now(t, ctx)
	assert.Equal(t, []string{"today"}, titles(now.DueToday))
	assert.Empty(t, now.StillOpen)
	assert.Empty(t, now.AnyTime, "a repeating task is never under Any time")
	f.toDay(9)
	now = f.now(t, ctx)
	assert.Equal(t, []string{"later"}, titles(now.DueToday))
	assert.Equal(t, []string{"today"}, titles(now.StillOpen))
	assert.Empty(t, now.AnyTime)

	// The date rules are the engine's.
	for name, c := range map[string]struct {
		s      schedule.Schedule
		field  string
		reason schedule.Reason
	}{
		"a first due date in the past":      {every(1, schedule.Days, 8), "afterCompletion.firstDue", schedule.FirstDuePast},
		"an end date before the first date": {until(every(1, schedule.Days, 12), 11), "afterCompletion.end", schedule.EndBeforeStart},
		"every 1000":                        {every(1000, schedule.Days, 12), "afterCompletion.interval.every", schedule.EveryOutOfRange},
	} {
		_, err := f.svc.Create(ctx, service.TaskInput{Title: "x", Schedule: c.s})
		var invalid *schedule.ValidationError
		require.ErrorAs(t, err, &invalid, name)
		assert.Equal(t, c.field, invalid.Field, name)
		assert.Equal(t, c.reason, invalid.Reason, name)
	}
	assert.Len(t, f.repo.tasks, 2, "nothing more was saved")
}

func TestCompletingARepeatingTaskSetsTheNextOne(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "secret filter", every(1, schedule.Weeks, 6))
	first := f.openOf(t, ctx, task.ID)
	locks, counted := f.repo.locked, f.repo.counted

	next := f.complete(t, ctx, first.ID)
	assert.Equal(t, day(13), next, "one interval after the day it was done")
	assert.Equal(t, schedule.Done, f.repo.occurrences[first.ID].State)
	opened := f.openOf(t, ctx, task.ID)
	assert.Equal(t, day(13), opened.Due)
	require.NotNil(t, opened.FollowsID)
	assert.Equal(t, first.ID, *opened.FollowsID, "it records the occurrence it follows")
	assert.Equal(t, locks, f.repo.locked, "completing takes only the task's row, never the household's lock")
	assert.Equal(t, counted, f.repo.counted, "and never counts against the ceiling")

	line := f.logs.One("occurrence completed")
	assert.Equal(t, first.ID.String(), line.Str(observability.KeyOccurrenceID))
	assert.Equal(t, opened.ID.String(), line.Str(observability.KeyNextOccurrenceID))
	assert.NotContains(t, f.logs.Text(), "secret filter")
	assert.Len(t, f.pub.msgs, 2, "the creation and the completion")

	// Done late: counted from the day it was done.
	f.toDay(20)
	next = f.complete(t, ctx, opened.ID)
	assert.Equal(t, day(27), next)

	// Discarded: counted from the day of the discard too.
	f.toDay(22)
	discarded, err := f.svc.Discard(ctx, f.openOf(t, ctx, task.ID).ID)
	require.NoError(t, err)
	assert.Equal(t, day(29), discarded.Date)
	assert.Equal(t, day(29), f.openOf(t, ctx, task.ID).Due)
	assert.NotEmpty(t, f.logs.One("occurrence discarded").Str(observability.KeyNextOccurrenceID))

	// Done very early: the next one can be earlier than the one just done.
	daily := f.create(t, ctx, "daily", every(1, schedule.Days, 31))
	assert.Equal(t, day(23), f.complete(t, ctx, f.openOf(t, ctx, daily.ID).ID))

	// A one-off task has nothing next.
	once := f.create(t, ctx, "once", noDate())
	assert.True(t, f.complete(t, ctx, f.openOf(t, ctx, once.ID).ID).IsZero())
	assert.Empty(t, f.logs.Find("occurrence completed")[3].Str(observability.KeyNextOccurrenceID))
}

func TestARepeatingTaskEndsAtItsEndDate(t *testing.T) {
	f, ctx := newTasksFixture(t)
	ends := f.create(t, ctx, "ends", until(every(1, schedule.Weeks, 6), 12))
	last := f.create(t, ctx, "last", until(every(1, schedule.Weeks, 6), 13))

	assert.True(t, f.complete(t, ctx, f.openOf(t, ctx, ends.ID).ID).IsZero(), "the 13th is after the end date")
	_, err := memOccurrences{f.repo}.GetOpen(ctx, ends.ID)
	require.ErrorIs(t, err, store.ErrNotFound, "nothing follows")
	assert.Equal(t, day(13), f.complete(t, ctx, f.openOf(t, ctx, last.ID).ID), "the end date is inclusive")
	f.toDay(13)
	assert.Equal(t, []string{"last"}, titles(f.now(t, ctx).DueToday))
}

func TestUndoTakesTheNextOneBack(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "t", every(1, schedule.Weeks, 6))
	first := f.openOf(t, ctx, task.ID)

	for _, act := range []func(context.Context, uuid.UUID) (service.Following, error){f.svc.Complete, f.svc.Discard} {
		_, err := act(ctx, first.ID)
		require.NoError(t, err)
		next := f.openOf(t, ctx, task.ID)
		f.clock.Advance(service.DefaultUndoWindow)
		require.NoError(t, f.svc.Undo(ctx, first.ID))

		back := f.openOf(t, ctx, task.ID)
		assert.Equal(t, store.Occurrence{ID: first.ID, TaskID: task.ID, State: schedule.Open, Due: day(6), CreatedAt: first.CreatedAt}, back,
			"back where it was, the recorded action cleared")
		_, kept := f.repo.occurrences[next.ID]
		assert.False(t, kept, "the next one is removed, not kept under another state")
		line := f.logs.Find("occurrence reopened")
		assert.Equal(t, next.ID.String(), line[len(line)-1].Str(observability.KeyNextOccurrenceID))
	}
	assert.Equal(t, 2, f.repo.deleted)
	assert.Len(t, f.repo.occurrences, 1)
}

func TestUndoIsRefusedOnceTheNextOneWasTouched(t *testing.T) {
	f, ctx := newTasksFixture(t)
	setUp := func(t *testing.T) (store.Task, store.Occurrence, store.Occurrence) {
		t.Helper()
		task := f.create(t, ctx, "t", every(1, schedule.Weeks, 6))
		first := f.openOf(t, ctx, task.ID)
		f.complete(t, ctx, first.ID)
		return task, first, f.openOf(t, ctx, task.ID)
	}
	refused := func(t *testing.T, first store.Occurrence) {
		t.Helper()
		published := len(f.pub.msgs)
		assert.ErrorIs(t, f.svc.Undo(ctx, first.ID), service.ErrCannotUndo)
		assert.Equal(t, schedule.Done, f.repo.occurrences[first.ID].State)
		assert.Len(t, f.pub.msgs, published, "a refusal publishes nothing")
	}

	t.Run("completed", func(t *testing.T) {
		_, first, next := setUp(t)
		f.complete(t, ctx, next.ID)
		refused(t, first)
		assert.Equal(t, schedule.Done, f.repo.occurrences[next.ID].State)
	})
	t.Run("discarded", func(t *testing.T) {
		_, first, next := setUp(t)
		_, err := f.svc.Discard(ctx, next.ID)
		require.NoError(t, err)
		refused(t, first)
		assert.Equal(t, schedule.Discarded, f.repo.occurrences[next.ID].State)
	})
	t.Run("superseded by a schedule edit", func(t *testing.T) {
		task, first, next := setUp(t)
		_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(1, schedule.Weeks, 8)})
		require.NoError(t, err)
		refused(t, first)
		assert.Equal(t, schedule.Superseded, f.repo.occurrences[next.ID].State)
		assert.Equal(t, day(8), f.openOf(t, ctx, task.ID).Due)
	})
	t.Run("kept by an edit of only the interval", func(t *testing.T) {
		task, first, next := setUp(t)
		_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(3, schedule.Weeks, 6)})
		require.NoError(t, err)
		require.NoError(t, f.svc.Undo(ctx, first.ID), "the next one is untouched: the undo goes through")
		_, kept := f.repo.occurrences[next.ID]
		assert.False(t, kept)
		assert.Equal(t, first.ID, f.openOf(t, ctx, task.ID).ID)
	})
	t.Run("accepted once the next one was done and that undone", func(t *testing.T) {
		task, first, next := setUp(t)
		f.complete(t, ctx, next.ID)
		require.NoError(t, f.svc.Undo(ctx, next.ID))
		require.Equal(t, next.ID, f.openOf(t, ctx, task.ID).ID, "the next one is open again")
		require.NoError(t, f.svc.Undo(ctx, first.ID), "it is open and the latest again: the undo goes through")
		_, kept := f.repo.occurrences[next.ID]
		assert.False(t, kept)
		assert.Equal(t, first.ID, f.openOf(t, ctx, task.ID).ID)
	})
	t.Run("too late", func(t *testing.T) {
		task, first, next := setUp(t)
		f.clock.Advance(service.DefaultUndoWindow + time.Microsecond)
		refused(t, first)
		assert.Equal(t, next.ID, f.openOf(t, ctx, task.ID).ID, "the next one stays")
	})
}

// Completing, discarding and undoing a repeating task never change how many
// tasks have something to do, so none of them is refused at the ceiling.
func TestRepeatingTasksAtTheCeiling(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "t", every(1, schedule.Days, 6))
	f.repo.extraOpen = service.MaxOpenTasks - 1 // exactly the ceiling
	_, err := f.svc.Create(ctx, service.TaskInput{Title: "one too many", Schedule: noDate()})
	require.ErrorIs(t, err, service.ErrTooManyTasks)

	for range 3 {
		first := f.openOf(t, ctx, task.ID)
		f.complete(t, ctx, first.ID)
		assert.Equal(t, service.MaxOpenTasks, f.openCount(t, ctx))
		require.NoError(t, f.svc.Undo(ctx, first.ID), "at the ceiling, an undo that takes the next one back is accepted")
		assert.Equal(t, service.MaxOpenTasks, f.openCount(t, ctx))
		_, err := f.svc.Discard(ctx, first.ID)
		require.NoError(t, err)
		assert.Equal(t, service.MaxOpenTasks, f.openCount(t, ctx))
		require.NoError(t, f.svc.Undo(ctx, first.ID))
	}

	// A series that ended frees its place; undoing that brings one back, so
	// the ceiling holds as for a one-off task.
	f.repo.extraOpen = 0
	ended := f.create(t, ctx, "ended", until(every(1, schedule.Weeks, 6), 12))
	f.repo.extraOpen = service.MaxOpenTasks - 2
	last := f.openOf(t, ctx, ended.ID)
	assert.True(t, f.complete(t, ctx, last.ID).IsZero())
	f.create(t, ctx, "takes the place", noDate())
	assert.ErrorIs(t, f.svc.Undo(ctx, last.ID), service.ErrCannotUndo)
	assert.Equal(t, schedule.Done, f.repo.occurrences[last.ID].State)
}

func TestEditingOnlyTheIntervalOrTheEndKeepsTheOccurrence(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "t", every(1, schedule.Weeks, 6))
	open := f.openOf(t, ctx, task.ID)
	f.toDay(8) // the first due date has passed

	_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(2, schedule.Weeks, 6)})
	require.NoError(t, err, "the first due date is not checked again")
	assert.Equal(t, open, f.openOf(t, ctx, task.ID), "the occurrence on the list is kept as it is")
	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: until(every(2, schedule.Weeks, 6), 31)})
	require.NoError(t, err)
	assert.Equal(t, open, f.openOf(t, ctx, task.ID), "a new end date keeps it too")

	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: until(every(2, schedule.Weeks, 6), 7)})
	var invalid *schedule.ValidationError
	require.ErrorAs(t, err, &invalid)
	assert.Equal(t, schedule.EndPast, invalid.Reason, "a changed end date is not in the past")

	// The new interval counts from the next completion.
	assert.Equal(t, day(22), f.complete(t, ctx, open.ID))

	// An unchanged end date that has passed is not checked again.
	f.toDay(31)
	f.clock.Advance(48 * time.Hour) // 2 January 2027
	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "renamed", Schedule: until(every(3, schedule.Weeks, 6), 31)})
	require.NoError(t, err)
}

// An end date moved earlier than the occurrence already on the list keeps
// that occurrence, and nothing follows it.
func TestAKeptOccurrencePastANewEndDateIsTheLast(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "t", every(1, schedule.Weeks, 6))
	f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID)
	kept := f.openOf(t, ctx, task.ID)
	require.Equal(t, day(13), kept.Due)

	_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: until(every(1, schedule.Weeks, 6), 10)})
	require.NoError(t, err)
	require.Equal(t, kept, f.openOf(t, ctx, task.ID), "the occurrence on the list is kept, past the end date")

	assert.True(t, f.complete(t, ctx, kept.ID).IsZero(), "no next date")
	_, err = memOccurrences{f.repo}.GetOpen(ctx, task.ID)
	assert.ErrorIs(t, err, store.ErrNotFound, "nothing follows it")
}

func TestARepeatingTaskThatEndedComesBack(t *testing.T) {
	f, ctx := newTasksFixture(t)
	t.Run("a later end date, the interval unchanged", func(t *testing.T) {
		f.toDay(6)
		task := f.create(t, ctx, "t", until(every(1, schedule.Weeks, 6), 12))
		f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID)
		f.toDay(13) // past the end date
		_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: until(every(2, schedule.Weeks, 6), 12)})
		require.NoError(t, err)
		_, err = memOccurrences{f.repo}.GetOpen(ctx, task.ID)
		require.ErrorIs(t, err, store.ErrNotFound, "changing only the interval of an ended series leaves it ended")

		_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: until(every(2, schedule.Weeks, 6), 31)})
		require.NoError(t, err)
		assert.Equal(t, day(13), f.openOf(t, ctx, task.ID).Due, "due on the day of the edit")
	})
	t.Run("the end date not passed yet, only the interval changed", func(t *testing.T) {
		f.toDay(6)
		task := f.create(t, ctx, "t", until(every(1, schedule.Weeks, 6), 12))
		f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID)
		_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: until(every(2, schedule.Weeks, 6), 12)})
		require.NoError(t, err)
		_, err = memOccurrences{f.repo}.GetOpen(ctx, task.ID)
		assert.ErrorIs(t, err, store.ErrNotFound, "changing only the interval of an ended series leaves it ended")
	})
	t.Run("a new first due date", func(t *testing.T) {
		f.toDay(6)
		task := f.create(t, ctx, "t", until(every(1, schedule.Weeks, 6), 12))
		f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID)
		_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(1, schedule.Weeks, 10)})
		require.NoError(t, err)
		assert.Equal(t, day(10), f.openOf(t, ctx, task.ID).Due, "a schedule change starts anew even with nothing open")
	})
	t.Run("at the ceiling", func(t *testing.T) {
		f.toDay(6)
		task := f.create(t, ctx, "t", until(every(1, schedule.Weeks, 6), 12))
		f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID)
		f.repo.extraOpen = service.MaxOpenTasks - f.openCount(t, ctx)
		defer func() { f.repo.extraOpen = 0 }()
		_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: until(every(1, schedule.Weeks, 6), 31)})
		assert.ErrorIs(t, err, service.ErrTooManyTasks, "coming back adds one")
	})
}

func TestChangingTheKindIsAScheduleChange(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "t", onDay(7))
	once := f.openOf(t, ctx, task.ID)

	_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(1, schedule.Months, 6)})
	require.NoError(t, err)
	assert.Equal(t, schedule.Superseded, f.repo.occurrences[once.ID].State)
	repeating := f.openOf(t, ctx, task.ID)
	assert.Equal(t, day(6), repeating.Due, "started as if just created")
	assert.Nil(t, repeating.FollowsID, "an edit's occurrence follows no action")

	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: noDate()})
	require.NoError(t, err)
	assert.Equal(t, schedule.Superseded, f.repo.occurrences[repeating.ID].State)
	assert.True(t, f.openOf(t, ctx, task.ID).Due.IsZero())

	// The kind's own date rules hold for the change.
	f.toDay(8)
	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(1, schedule.Months, 7)})
	var invalid *schedule.ValidationError
	require.ErrorAs(t, err, &invalid)
	assert.Equal(t, schedule.FirstDuePast, invalid.Reason)

	// A new first due date is a schedule change too.
	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(1, schedule.Months, 8)})
	require.NoError(t, err)
	second := f.openOf(t, ctx, task.ID)
	_, err = f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: every(1, schedule.Months, 9)})
	require.NoError(t, err)
	assert.Equal(t, schedule.Superseded, f.repo.occurrences[second.ID].State)
	assert.Equal(t, day(9), f.openOf(t, ctx, task.ID).Due)
}

// The preview of an edit gives the dates saving would give: an unchanged
// schedule whose date has passed is not refused as being in the past.
func TestPreviewingTheEditOfATask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	svc := service.NewScheduleService(f.clock.Now, oneHousehold{timeZone: "Pacific/Auckland"}, lockedTx{&f.repo.mu},
		service.NewMemberLimiter(60, 100, f.clock.Now)).WithTasks(f.repo, memOccurrences{f.repo})
	repeating := f.create(t, ctx, "r", every(1, schedule.Weeks, 6))
	once := f.create(t, ctx, "o", onDay(6))
	f.toDay(8)

	_, err := svc.Preview(ctx, every(1, schedule.Weeks, 6), nil)
	var invalid *schedule.ValidationError
	require.ErrorAs(t, err, &invalid, "as a new task, its first due date is in the past")
	assert.Equal(t, schedule.FirstDuePast, invalid.Reason)

	got, err := svc.PreviewEdit(ctx, repeating.ID, every(1, schedule.Weeks, 6), 0, nil)
	require.NoError(t, err, "unchanged, it is not checked again")
	assert.Equal(t, []schedule.Date{day(6), day(13), day(20)}, got.NextDates, "starting with the date it has on Now")
	assert.Equal(t, "Every week, counted from the day it was last done.", got.Sentence)

	got, err = svc.PreviewEdit(ctx, repeating.ID, every(1, schedule.Weeks, 6), schedule.AutoDiscard, nil)
	require.NoError(t, err, "the same schedule, switched to auto-discard")
	assert.Equal(t, []schedule.Date{day(13), day(20), day(27)}, got.NextDates,
		"the overdue occurrence would expire, as saving would: the next is counted from its date")
	got, err = svc.PreviewEdit(ctx, repeating.ID, every(1, schedule.Weeks, 6), schedule.StaysUntilHandled, nil)
	require.NoError(t, err)
	assert.Equal(t, []schedule.Date{day(6), day(13), day(20)}, got.NextDates, "its own policy, said explicitly")

	got, err = svc.PreviewEdit(ctx, repeating.ID, until(every(2, schedule.Weeks, 6), 25), 0, nil)
	require.NoError(t, err, "only the interval and the end date changed")
	assert.Equal(t, []schedule.Date{day(6), day(20)}, got.NextDates)

	_, err = svc.PreviewEdit(ctx, repeating.ID, every(1, schedule.Weeks, 7), 0, nil)
	require.ErrorAs(t, err, &invalid, "a changed first due date follows the rules of a new one")
	assert.Equal(t, schedule.FirstDuePast, invalid.Reason)

	got, err = svc.PreviewEdit(ctx, once.ID, onDay(6), 0, nil)
	require.NoError(t, err, "a one-off task from an earlier day too")
	assert.Equal(t, []schedule.Date{day(6)}, got.NextDates)

	got, err = svc.PreviewEdit(ctx, once.ID, every(3, schedule.Days, 8), 0, nil)
	require.NoError(t, err, "another kind starts anew from today")
	assert.Equal(t, []schedule.Date{day(8), day(11), day(14)}, got.NextDates)

	_, err = svc.PreviewEdit(ctx, uuid.New(), noDate(), 0, nil)
	assert.ErrorIs(t, err, service.ErrTaskNotFound)
	assert.Equal(t, day(6), f.openOf(t, ctx, repeating.ID).Due, "nothing is saved")
}

// A completion that read the next occurrence just before an undo took it
// back finds it gone once it holds the task's row: the ordinary "not found",
// never a failure.
func TestActingOnANextOccurrenceTakenBackMeanwhile(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "t", every(1, schedule.Days, 6))
	f.complete(t, ctx, f.openOf(t, ctx, task.ID).ID)
	next := f.openOf(t, ctx, task.ID)
	f.repo.waited = func() {
		f.repo.waited = nil
		delete(f.repo.occurrences, next.ID) // the undo, committed while this one waited
	}
	_, err := f.svc.Complete(ctx, next.ID)
	assert.ErrorIs(t, err, service.ErrOccurrenceNotFound)
}

// A completion and a discard answer the occurrence they set, id and date, for
// every kind of task; nothing when nothing follows.
func TestActingAnswersTheOccurrenceThatFollows(t *testing.T) {
	f, ctx := newTasksFixture(t)
	actions := map[string]func(context.Context, uuid.UUID) (service.Following, error){
		"complete": f.svc.Complete, "discard": f.svc.Discard,
	}
	for name, act := range actions {
		t.Run(name, func(t *testing.T) {
			f.toDay(6)
			follows := func(t *testing.T, in schedule.Schedule, date schedule.Date) {
				t.Helper()
				task := f.create(t, ctx, "t", in)
				next, err := act(ctx, f.openOf(t, ctx, task.ID).ID)
				require.NoError(t, err)
				opened := f.openOf(t, ctx, task.ID)
				assert.Equal(t, service.Following{ID: opened.ID, Date: date}, next)
			}
			nothing := func(t *testing.T, in schedule.Schedule) {
				t.Helper()
				task := f.create(t, ctx, "t", in)
				next, err := act(ctx, f.openOf(t, ctx, task.ID).ID)
				require.NoError(t, err)
				assert.Zero(t, next)
			}
			t.Run("after completion", func(t *testing.T) { follows(t, every(1, schedule.Weeks, 6), day(13)) })
			t.Run("calendar", func(t *testing.T) { follows(t, calendarEvery(1, schedule.Weeks, 6), day(13)) })
			t.Run("one-off", func(t *testing.T) { nothing(t, noDate()) })
			t.Run("past the end date", func(t *testing.T) { nothing(t, until(every(1, schedule.Weeks, 6), 10)) })
		})
	}
}

// calendarEvery is a calendar task every n units from the given day of
// December 2026.
func calendarEvery(n int, unit schedule.Unit, from int) schedule.Schedule {
	return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.EveryInterval, Every: n, Unit: unit, From: day(from),
	}}
}
