package postgres

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// newSteps are steps with new ids and the texts.
func newSteps(texts ...string) []store.TaskStep {
	steps := make([]store.TaskStep, len(texts))
	for i, text := range texts {
		steps[i] = store.TaskStep{ID: newID(), Text: text}
	}
	return steps
}

func (d testDB) setSteps(t *testing.T, task, by uuid.UUID, steps ...store.TaskStep) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error { return NewTaskRepository().SetSteps(ctx, task, steps, by, at) })
}

func (d testDB) stepsOf(t *testing.T, task uuid.UUID) []store.TaskStep {
	t.Helper()
	var steps []store.TaskStep
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		steps, err = NewTaskRepository().StepsOf(ctx, task)
		return err
	}))
	return steps
}

func (d testDB) setTicked(t *testing.T, o store.Occurrence, step uuid.UUID, ticked bool) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error { return NewOccurrenceRepository().SetTicked(ctx, o, step, ticked, at) })
}

// ticked is the steps with those at the places ticked.
func ticked(steps []store.TaskStep, places ...int) []store.TaskStep {
	out := append([]store.TaskStep(nil), steps...)
	for _, i := range places {
		out[i].Ticked = true
	}
	return out
}

func (d testDB) stepRows(t *testing.T, task uuid.UUID) []int {
	t.Helper()
	return []int{
		count(t, t.Context(), d.owner, `SELECT count(*) FROM task_steps WHERE task_id = $1 AND deleted_at IS NULL`, task),
		count(t, t.Context(), d.owner, `SELECT count(*) FROM task_steps WHERE task_id = $1`, task),
	}
}

func TestTheStepsOfATaskAreStored(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	task, occ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	other, _ := d.addTask(t, store.TaskFields{Title: "o", Schedule: noDate})
	assert.Empty(t, d.stepsOf(t, task.ID))

	steps := newSteps("a", "b", "c")
	require.NoError(t, d.setSteps(t, task.ID, sam, steps...))
	assert.Equal(t, steps, d.stepsOf(t, task.ID), "in the order given")
	require.NoError(t, d.setTicked(t, occ, steps[0].ID, true))

	// Renamed and moved, a step keeps its row and its tick; one left out is marked.
	a, c := steps[0], steps[2]
	a.Text = "A"
	added := newSteps("d")[0]
	require.NoError(t, d.setSteps(t, task.ID, sam, c, added, a))
	a.Ticked = true
	assert.Equal(t, []store.TaskStep{c, added, a}, d.stepsOf(t, task.ID))
	assert.Equal(t, []int{3, 4}, d.stepRows(t, task.ID))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM task_steps WHERE id = $1 AND deleted_at = $2 AND deleted_by = $3`, steps[1].ID, at, sam))

	// Another task's step, and one taken away, are refused as a whole.
	theirs := newSteps("x")
	require.NoError(t, d.setSteps(t, other.ID, sam, theirs...))
	for name, id := range map[string]uuid.UUID{"another task's": theirs[0].ID, "removed": steps[1].ID} {
		require.ErrorIs(t, d.setSteps(t, task.ID, sam, store.TaskStep{ID: id, Text: "z"}), store.ErrTaskStepNotFound, name)
	}
	assert.Equal(t, []store.TaskStep{c, added, a}, d.stepsOf(t, task.ID))
	assert.Equal(t, theirs, d.stepsOf(t, other.ID))

	require.NoError(t, d.setSteps(t, task.ID, sam))
	assert.Empty(t, d.stepsOf(t, task.ID))
	assert.Equal(t, []int{0, 4}, d.stepRows(t, task.ID))

	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewTaskRepository().Delete(ctx, other.ID, sam, at) }))
	assert.Equal(t, []int{0, 1}, d.stepRows(t, other.ID), "deleting the task marks its steps")
}

func TestTheTicksOfAnOccurrence(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	task, occ := d.addRepeating(t, store.TaskFields{Title: "t"})
	other, otherOcc := d.addTask(t, store.TaskFields{Title: "o", Schedule: noDate})
	steps, theirs := newSteps("a", "b", "c"), newSteps("x")
	require.NoError(t, d.setSteps(t, task.ID, sam, steps...))
	require.NoError(t, d.setSteps(t, other.ID, sam, theirs...))

	require.NoError(t, d.setTicked(t, occ, steps[0].ID, true))
	require.NoError(t, d.setTicked(t, occ, steps[0].ID, true), "ticked already")
	require.NoError(t, d.setTicked(t, occ, steps[2].ID, true))
	require.NoError(t, d.setTicked(t, occ, steps[2].ID, false))
	require.NoError(t, d.setTicked(t, occ, steps[2].ID, false), "not ticked already")
	require.NoError(t, d.setTicked(t, otherOcc, theirs[0].ID, true))
	require.Error(t, d.setTicked(t, occ, theirs[0].ID, true), "another task's step")
	assert.Equal(t, ticked(steps, 0), d.stepsOf(t, task.ID))

	// Every read of a task carries them.
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		got, err := NewTaskRepository().Get(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, ticked(steps, 0), got.Steps)
		open, err := NewOccurrenceRepository().ListOpen(ctx)
		require.NoError(t, err)
		require.Len(t, open, 2)
		for _, o := range open {
			want := ticked(steps, 0)
			if o.Task.ID == other.ID {
				want = ticked(theirs, 0)
			}
			assert.Equal(t, want, o.Task.Steps)
		}
		forUpdate, err := NewTaskRepository().GetForUpdate(ctx, task.ID)
		require.NoError(t, err)
		assert.Empty(t, forUpdate.Steps)
		return nil
	}))

	// Closed, nothing of them is read, and no tick is taken; reopened, they
	// are as they were.
	occurrences := NewOccurrenceRepository()
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &sam, At: at})
	}))
	assert.Equal(t, steps, d.stepsOf(t, task.ID))
	require.Error(t, d.setTicked(t, occ, steps[1].ID, true))
	var next store.Occurrence
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		next, err = occurrences.OpenNext(ctx, newID(), task.ID, occ.ID, tomorrow, at)
		return err
	}))
	assert.Equal(t, steps, d.stepsOf(t, task.ID), "the next one starts with none")
	require.NoError(t, d.setTicked(t, next, steps[1].ID, true))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := occurrences.DeleteNext(ctx, next.ID); err != nil {
			return err
		}
		return occurrences.Reopen(ctx, occ.ID)
	}))
	assert.Equal(t, ticked(steps, 0), d.stepsOf(t, task.ID))

	// A paused task reads none.
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Discarded, On: tomorrow, By: &sam, At: at}); err != nil {
			return err
		}
		if _, err := NewTaskRepository().Pause(ctx, task.ID, at); err != nil {
			return err
		}
		paused, err := NewTaskRepository().ListPaused(ctx)
		require.NoError(t, err)
		require.Len(t, paused, 1)
		assert.Equal(t, steps, paused[0].Task.Steps)
		return nil
	}))
}

// Only the ticks of the steps that stay go over to another occurrence.
func TestTicksAreCopiedToAnotherOccurrence(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	task, occ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	steps := newSteps("a", "b", "c")
	require.NoError(t, d.setSteps(t, task.ID, sam, steps...))
	require.NoError(t, d.setTicked(t, occ, steps[0].ID, true))
	require.NoError(t, d.setTicked(t, occ, steps[1].ID, true))
	require.NoError(t, d.setSteps(t, task.ID, sam, steps[0], steps[2]))
	var next store.Occurrence
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		occurrences := NewOccurrenceRepository()
		if err := occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &sam, At: at}); err != nil {
			return err
		}
		var err error
		if next, err = occurrences.Open(ctx, newID(), task.ID, tomorrow, at); err != nil {
			return err
		}
		return occurrences.CopyTicks(ctx, occ.ID, next.ID)
	}))
	assert.Equal(t, []store.TaskStep{{ID: steps[0].ID, Text: "a", Ticked: true}, steps[2]}, d.stepsOf(t, task.ID))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM step_ticks WHERE occurrence_id = $1`, next.ID))
}

// The mark alone, on the step or its task, is enough to hide it.
func TestADeletedStepIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	for _, table := range []string{"task_steps", "tasks"} {
		task, _ := d.addTask(t, store.TaskFields{Title: table, Schedule: noDate})
		steps := newSteps("a")
		require.NoError(t, d.setSteps(t, task.ID, sam, steps...))
		id := map[string]uuid.UUID{"task_steps": steps[0].ID, "tasks": task.ID}[table]
		d.exec(t, `UPDATE `+table+` SET deleted_at = $2, deleted_by = $3 WHERE id = $1`, id, at, sam)
		assert.Empty(t, d.stepsOf(t, task.ID), table)
		if table == "task_steps" {
			d.staysAsItIs(t, table, id, func() {
				require.ErrorIs(t, d.setSteps(t, task.ID, sam, steps[0]), store.ErrTaskStepNotFound)
				require.NoError(t, d.setSteps(t, task.ID, sam))
				require.NoError(t, d.in(t, func(ctx context.Context) error { return NewTaskRepository().Delete(ctx, task.ID, sam, at) }))
			})
		}
	}
}

func TestRemovingAMemberClearsTheStepsTheyTookAway(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	kim := d.addMember(t, "Kim", "lime")
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	require.NoError(t, d.setSteps(t, task.ID, sam, newSteps("a")...))
	require.NoError(t, d.setSteps(t, task.ID, kim))
	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewMemberRepository().Delete(ctx, kim, sam, at) }))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM task_steps WHERE deleted_at IS NOT NULL AND deleted_by IS NULL`))
}
