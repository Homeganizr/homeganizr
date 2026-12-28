package service_test

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func withSteps(s schedule.Schedule, steps ...service.StepInput) service.TaskInput {
	return service.TaskInput{Title: "Clean", Schedule: s, Steps: &steps}
}

func texts(texts ...string) []service.StepInput {
	out := make([]service.StepInput, len(texts))
	for i, text := range texts {
		out[i] = service.StepInput{Text: text}
	}
	return out
}

func stepTexts(steps []store.TaskStep) []string {
	out := []string{}
	for _, s := range steps {
		out = append(out, s.Text)
	}
	return out
}

func ticked(steps []store.TaskStep) []bool {
	out := []bool{}
	for _, s := range steps {
		out = append(out, s.Ticked)
	}
	return out
}

// taskSteps is the task's steps, as the editor reads them.
func (f tasksFixture) taskSteps(t *testing.T, ctx context.Context, task uuid.UUID) []store.TaskStep {
	t.Helper()
	got, err := f.svc.Get(ctx, task)
	require.NoError(t, err)
	return got.Steps
}

func (f tasksFixture) tick(t *testing.T, ctx context.Context, task uuid.UUID, steps ...int) {
	t.Helper()
	open := f.openOf(t, ctx, task)
	has := f.taskSteps(t, ctx, task)
	for _, i := range steps {
		require.NoError(t, f.svc.SetStepTicked(ctx, open.ID, has[i].ID, true))
	}
}

func TestTheStepsOfATask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	bare, err := f.svc.Create(ctx, service.TaskInput{Title: "Bare", Schedule: noDate()})
	require.NoError(t, err)
	assert.Empty(t, bare.Steps)

	// Texts are cleaned as a title is; an id sent for a new task is ignored.
	claimed := uuid.New()
	task, err := f.svc.Create(ctx, withSteps(noDate(), service.StepInput{ID: &claimed, Text: "  Wipe   the top "}, service.StepInput{Text: "Sweep"}))
	require.NoError(t, err)
	assert.Equal(t, []string{"Wipe the top", "Sweep"}, stepTexts(task.Steps))
	assert.NotEqual(t, claimed, task.Steps[0].ID)
	assert.Equal(t, []bool{false, false}, ticked(task.Steps))
	assert.Equal(t, f.openOf(t, ctx, task.ID).ID, task.Open)

	full := make([]string, service.MaxTaskSteps)
	for i := range full {
		full[i] = fmt.Sprintf("Step %d", i)
	}
	_, err = f.svc.Create(ctx, withSteps(noDate(), texts(full...)...))
	require.NoError(t, err, "as many as a task can have")
	_, err = f.svc.Create(ctx, withSteps(noDate(), texts(strings.Repeat("é", 120))...))
	require.NoError(t, err, "characters are counted, not bytes")

	for name, tc := range map[string]struct {
		steps []string
		index int
		want  error
	}{
		"too many": {append(full, "one more"), 0, service.ErrTooManyTaskSteps},
		"blank":    {[]string{"a", "  "}, 1, service.ErrStepBlank},
		"too long": {[]string{strings.Repeat("é", 121)}, 0, service.ErrStepTooLong},
		"unusable": {[]string{"a", "b", "c\x00d"}, 2, service.ErrStepUnusable},
	} {
		tasks, sent := len(f.repo.tasks), len(f.pub.msgs)
		_, created := f.svc.Create(ctx, withSteps(noDate(), texts(tc.steps...)...))
		_, updated := f.svc.Update(ctx, task.ID, withSteps(noDate(), texts(tc.steps...)...))
		for _, err := range []error{created, updated} {
			require.ErrorIs(t, err, tc.want, name)
			var step *service.StepTextError
			if errors.As(err, &step) {
				assert.Equal(t, tc.index, step.Index, name)
			}
		}
		assert.Len(t, f.repo.tasks, tasks, name)
		assert.Len(t, f.pub.msgs, sent, name)
		assert.Equal(t, task.Steps, f.taskSteps(t, ctx, task.ID), name)
	}
}

func TestEditingTheStepsOfATask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task, err := f.svc.Create(ctx, withSteps(noDate(), texts("a", "b", "c")...))
	require.NoError(t, err)
	other, err := f.svc.Create(ctx, withSteps(noDate(), texts("x")...))
	require.NoError(t, err)
	f.tick(t, ctx, task.ID, 0, 1)
	a, b, c := task.Steps[0].ID, task.Steps[1].ID, task.Steps[2].ID

	kept, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Other", Schedule: noDate()})
	require.NoError(t, err)
	assert.Equal(t, []string{"a", "b", "c"}, stepTexts(kept.Steps), "left out, they stay")
	assert.Equal(t, []bool{true, true, false}, ticked(kept.Steps))

	// Renamed and moved steps keep their id and tick. An id of another task,
	// an unknown one and a repeated one make a new step.
	id := func(u uuid.UUID, text string) service.StepInput { return service.StepInput{ID: &u, Text: text} }
	got, err := f.svc.Update(ctx, task.ID, withSteps(noDate(),
		id(b, "B"), id(a, "a"), id(a, "again"), id(uuid.New(), "unknown"), id(other.Steps[0].ID, "stolen")))
	require.NoError(t, err)
	assert.Equal(t, []string{"B", "a", "again", "unknown", "stolen"}, stepTexts(got.Steps))
	assert.Equal(t, []bool{true, true, false, false, false}, ticked(got.Steps))
	assert.Equal(t, []uuid.UUID{b, a}, []uuid.UUID{got.Steps[0].ID, got.Steps[1].ID})
	assert.NotContains(t, []uuid.UUID{a, c, other.Steps[0].ID}, got.Steps[2].ID)
	assert.NotEqual(t, other.Steps[0].ID, got.Steps[4].ID)
	assert.Equal(t, other.Steps, f.taskSteps(t, ctx, other.ID), "the other task's is left alone")

	// A removed step's id makes a new, unticked one.
	got, err = f.svc.Update(ctx, task.ID, withSteps(noDate(), id(c, "c")))
	require.NoError(t, err)
	assert.NotEqual(t, c, got.Steps[0].ID)
	assert.Equal(t, []bool{false}, ticked(got.Steps))

	cleared, err := f.svc.Update(ctx, task.ID, withSteps(noDate()))
	require.NoError(t, err)
	assert.Empty(t, cleared.Steps)
}

func TestTickingAStep(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task, err := f.svc.Create(ctx, withSteps(noDate(), texts("a", "b")...))
	require.NoError(t, err)
	other, err := f.svc.Create(ctx, withSteps(noDate(), texts("x")...))
	require.NoError(t, err)
	a, b := task.Steps[0].ID, task.Steps[1].ID

	sent := len(f.pub.msgs)
	require.NoError(t, f.svc.SetStepTicked(ctx, task.Open, a, false), "as it is already")
	assert.Len(t, f.pub.msgs, sent, "nothing changed, nothing said")
	require.NoError(t, f.svc.SetStepTicked(ctx, task.Open, a, true))
	require.Len(t, f.pub.msgs, sent+1)
	assert.Equal(t, events.TypeTasksChanged, f.pub.msgs[sent].Type)
	require.NoError(t, f.svc.SetStepTicked(ctx, task.Open, a, true))
	assert.Len(t, f.pub.msgs, sent+1)
	require.NoError(t, f.svc.SetStepTicked(ctx, task.Open, b, true), "the last one")
	assert.Equal(t, schedule.Open, f.repo.occurrences[task.Open].State, "ticks complete nothing")
	require.NoError(t, f.svc.SetStepTicked(ctx, task.Open, b, false))
	assert.Equal(t, []bool{true, false}, ticked(f.taskSteps(t, ctx, task.ID)))
	assert.Equal(t, []bool{true, false}, ticked(f.now(t, ctx).AnyTime[0].Task.Steps))

	for name, err := range map[string]error{
		"unknown occurrence":     f.svc.SetStepTicked(ctx, uuid.New(), a, true),
		"unknown step":           f.svc.SetStepTicked(ctx, task.Open, uuid.New(), true),
		"another task's step":    f.svc.SetStepTicked(ctx, task.Open, other.Steps[0].ID, true),
		"another's, not ticking": f.svc.SetStepTicked(ctx, task.Open, other.Steps[0].ID, false),
	} {
		assert.ErrorIs(t, err, service.ErrOccurrenceNotFound, name)
	}
	_, err = f.svc.Update(ctx, task.ID, withSteps(noDate(), service.StepInput{ID: &b, Text: "b"}))
	require.NoError(t, err)
	assert.ErrorIs(t, f.svc.SetStepTicked(ctx, task.Open, a, true), service.ErrOccurrenceNotFound, "a removed step")

	require.NoError(t, errOf(f.svc.Complete(ctx, task.Open)))
	assert.ErrorIs(t, f.svc.SetStepTicked(ctx, task.Open, b, true), service.ErrOccurrenceNotOpen, "done")
	require.NoError(t, errOf(f.svc.Discard(ctx, other.Open)))
	assert.ErrorIs(t, f.svc.SetStepTicked(ctx, other.Open, other.Steps[0].ID, true), service.ErrOccurrenceNotOpen, "discarded")
	require.NoError(t, f.svc.Delete(ctx, task.ID))
	assert.ErrorIs(t, f.svc.SetStepTicked(ctx, task.Open, b, true), service.ErrOccurrenceNotFound, "a deleted task")

	require.Error(t, f.svc.SetStepTicked(t.Context(), task.Open, b, true), "signed out")
	gone := auth.With(ctx, auth.Identity{MemberID: uuid.New()})
	require.Error(t, f.svc.SetStepTicked(gone, other.Open, other.Steps[0].ID, true), "a removed member")

	f.svc.Limiter = service.NewMemberLimiter(60, 1, f.clock.Now)
	_ = f.svc.SetStepTicked(ctx, uuid.New(), a, true)
	var tooMany *service.TooManyError
	require.ErrorAs(t, f.svc.SetStepTicked(ctx, uuid.New(), a, true), &tooMany)
	assert.Equal(t, service.LimitTaskWrites, tooMany.Limit)
}

// Ticks are of one occurrence: the next one starts with none.
func TestTicksBelongToTheOccurrence(t *testing.T) {
	f, ctx := newTasksFixture(t)
	after := every(1, schedule.Weeks, 6)
	daily := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.EveryInterval, Every: 1, Unit: schedule.Days, From: day(6),
	}}
	create := func(s schedule.Schedule) service.SavedTask {
		t.Helper()
		f.clock.Advance(time.Second)
		task, err := f.svc.Create(ctx, withSteps(s, texts("a", "b")...))
		require.NoError(t, err)
		f.tick(t, ctx, task.ID, 0)
		return task
	}
	none, first := []bool{false, false}, []bool{true, false}

	for name, act := range map[string]func(context.Context, uuid.UUID) (service.Following, error){"done": f.svc.Complete, "discarded": f.svc.Discard} {
		t.Run(name, func(t *testing.T) {
			task := create(after)
			next, err := act(ctx, task.Open)
			require.NoError(t, err)
			assert.Equal(t, none, ticked(f.taskSteps(t, ctx, task.ID)))
			require.NoError(t, f.svc.SetStepTicked(ctx, next.ID, task.Steps[1].ID, true))
			require.NoError(t, f.svc.Undo(ctx, task.Open))
			assert.Equal(t, first, ticked(f.taskSteps(t, ctx, task.ID)), "exactly what was ticked before")
		})
	}
	t.Run("a finished one-off task reads none", func(t *testing.T) {
		task := create(noDate())
		require.NoError(t, errOf(f.svc.Complete(ctx, task.Open)))
		assert.Equal(t, none, ticked(f.taskSteps(t, ctx, task.ID)))
		got, err := f.svc.Get(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, uuid.Nil, got.Open)
	})
	t.Run("an edit that replaces the occurrence carries them over", func(t *testing.T) {
		task := create(onDay(8))
		got, err := f.svc.Update(ctx, task.ID, withSteps(onDay(9),
			service.StepInput{ID: &task.Steps[1].ID, Text: "b"}, service.StepInput{ID: &task.Steps[0].ID, Text: "A"}))
		require.NoError(t, err)
		assert.NotEqual(t, task.Open, got.Open)
		assert.Equal(t, f.openOf(t, ctx, task.ID).ID, got.Open)
		assert.Equal(t, []bool{false, true}, ticked(got.Steps))
		assert.Equal(t, got.Steps, f.taskSteps(t, ctx, task.ID))
	})
	t.Run("paused and resumed", func(t *testing.T) {
		task := create(after)
		paused, err := f.svc.Pause(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, none, ticked(paused.Steps))
		assert.Equal(t, uuid.Nil, paused.Open)
		list, err := f.svc.ListTasks(ctx)
		require.NoError(t, err)
		require.NotEmpty(t, list.Paused)
		assert.Equal(t, none, ticked(list.Paused[0].Task.Steps))
		resumed, err := f.svc.Resume(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, none, ticked(resumed.Steps))
		assert.Equal(t, f.openOf(t, ctx, task.ID).ID, resumed.Open)
		assert.Equal(t, none, ticked(f.taskSteps(t, ctx, task.ID)))
	})
	t.Run("a missed one rolled forward", func(t *testing.T) {
		in := withSteps(daily, texts("a", "b")...)
		in.Policy = schedule.AutoDiscard
		task, err := f.svc.Create(ctx, in)
		require.NoError(t, err)
		f.tick(t, ctx, task.ID, 0)
		f.clock.Advance(3 * 24 * time.Hour)
		got, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "t", Schedule: daily})
		require.NoError(t, err)
		assert.NotEqual(t, task.Open, got.Open)
		assert.Equal(t, none, ticked(got.Steps))
	})
	t.Run("ended by its day, before anything recorded that", func(t *testing.T) {
		in := withSteps(daily, texts("a", "b")...)
		in.Policy = schedule.AutoDiscard
		task, err := f.svc.Create(ctx, in)
		require.NoError(t, err)
		f.clock.Advance(24 * time.Hour)
		sent := len(f.pub.msgs)
		require.ErrorIs(t, f.svc.SetStepTicked(ctx, task.Open, task.Steps[0].ID, true), service.ErrOccurrenceNotOpen)
		assert.Len(t, f.pub.msgs, sent)
	})
	t.Run("ended by an edit of the miss policy", func(t *testing.T) {
		f, ctx := newTasksFixture(t)
		weekly := daily
		weekly.Calendar.Unit = schedule.Weeks
		in := withSteps(weekly, texts("a", "b")...)
		in.Policy = schedule.StaysUntilHandled
		task, err := f.svc.Create(ctx, in)
		require.NoError(t, err)
		f.clock.Advance(2 * 24 * time.Hour)
		f.tick(t, ctx, task.ID, 0)
		in.Policy, in.Steps = schedule.AutoDiscard, nil
		got, err := f.svc.Update(ctx, task.ID, in)
		require.NoError(t, err)
		require.NotEqual(t, task.Open, got.Open)
		assert.Equal(t, none, ticked(got.Steps), "the next one starts with none")
	})
}
