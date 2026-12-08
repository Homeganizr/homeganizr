package postgres

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// errRollback ends a transaction a test only looks inside.
var errRollback = errors.New("rolled back")

var weekly = schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
	Interval: schedule.Interval{Every: 1, Unit: schedule.Weeks}, FirstDue: tomorrow,
}}

// addRepeating creates a repeating task of hh with its open occurrence.
func (d tenancyDB) addRepeating(t *testing.T, hh uuid.UUID, f store.TaskFields) (store.Task, store.Occurrence) {
	t.Helper()
	f.Schedule = weekly
	var task store.Task
	var occ store.Occurrence
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		var err error
		if task, err = NewTaskRepository().Create(ctx, newID(), f, at); err != nil {
			return err
		}
		occ, err = NewOccurrenceRepository().Open(ctx, newID(), task.ID, tomorrow, at)
		return err
	}))
	return task, occ
}

func TestATaskIsPausedAndResumed(t *testing.T) {
	d := newTenancyDB(t)
	hh, member := d.household(t, "a@example.com")
	room := d.addRoom(t, hh, "Kitchen")
	tasks, occurrences := NewTaskRepository(), NewOccurrenceRepository()
	task, occ := d.addRepeating(t, hh, store.TaskFields{Title: "Plants", Notes: "n", AssigneeID: &member, RoomID: &room.ID})
	running, _ := d.addRepeating(t, hh, store.TaskFields{Title: "Bins"})

	require.ErrorIs(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		require.NoError(t, occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Discarded, On: tomorrow, By: &member, At: at}))
		paused, err := tasks.Pause(ctx, task.ID, at)
		require.NoError(t, err)
		assert.True(t, paused.Paused)
		assert.True(t, task.UpdatedAt.Equal(paused.UpdatedAt), "a pause is not an edit")
		got, err := tasks.Get(ctx, task.ID)
		require.NoError(t, err)
		assert.True(t, got.Paused)

		n, err := tasks.CountPaused(ctx)
		require.NoError(t, err)
		assert.Equal(t, 1, n)
		list, err := tasks.ListPaused(ctx)
		require.NoError(t, err)
		require.Len(t, list, 1)
		assert.Equal(t, task.ID, list[0].Task.ID)
		assert.True(t, list[0].Task.Paused)
		assert.Equal(t, weekly, list[0].Task.Schedule)
		assert.Empty(t, list[0].Task.Notes, "a list does not carry notes")
		require.NotNil(t, list[0].Assignee)
		assert.Equal(t, member, list[0].Assignee.ID)
		require.NotNil(t, list[0].Room)
		assert.Equal(t, "Kitchen", list[0].Room.Name)

		// A paused task holds no open occurrence and is not counted open,
		// even if one were opened by mistake.
		_, err = occurrences.Open(ctx, newID(), task.ID, tomorrow, at)
		require.NoError(t, err)
		open, err := occurrences.ListOpen(ctx)
		require.NoError(t, err)
		require.Len(t, open, 1)
		assert.Equal(t, running.ID, open[0].Task.ID, "Now reads no paused task")
		n, err = tasks.CountOpen(ctx)
		require.NoError(t, err)
		assert.Equal(t, 1, n)
		return errRollback
	}), errRollback)

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		require.NoError(t, occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Discarded, On: tomorrow, By: &member, At: at}))
		_, err := tasks.Pause(ctx, task.ID, at)
		require.NoError(t, err)
		resumed, err := tasks.Resume(ctx, task.ID)
		require.NoError(t, err)
		assert.False(t, resumed.Paused)
		n, err := tasks.CountPaused(ctx)
		require.NoError(t, err)
		assert.Zero(t, n)
		return nil
	}))
}

func TestOnlyARepeatingTaskIsPaused(t *testing.T) {
	d := newTenancyDB(t)
	hh, _ := d.household(t, "a@example.com")
	task, _ := d.addTask(t, hh, store.TaskFields{Title: "t", Schedule: noDate})
	err := d.inHousehold(t, hh, func(ctx context.Context) error {
		_, err := NewTaskRepository().Pause(ctx, task.ID, at)
		return err
	})
	require.Error(t, err, "the table refuses a paused one-off")
}

func TestADeletedTaskIsKeptButHidden(t *testing.T) {
	d := newTenancyDB(t)
	hh, member := d.household(t, "a@example.com")
	tasks, occurrences := NewTaskRepository(), NewOccurrenceRepository()
	task, occ := d.addRepeating(t, hh, store.TaskFields{Title: "Plants"})
	pausedTask, pausedOcc := d.addRepeating(t, hh, store.TaskFields{Title: "Paused"})

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		for _, o := range []store.Occurrence{occ, pausedOcc} {
			require.NoError(t, occurrences.Close(ctx, o.ID, store.Action{State: schedule.Discarded, On: tomorrow, By: &member, At: at}))
		}
		_, err := tasks.Pause(ctx, pausedTask.ID, at)
		require.NoError(t, err)
		require.NoError(t, tasks.Delete(ctx, task.ID, member, at))
		require.NoError(t, tasks.Delete(ctx, pausedTask.ID, member, at), "a paused task is deleted too")
		assert.ErrorIs(t, tasks.Delete(ctx, task.ID, member, at), store.ErrNotFound, "a task is deleted once")
		return nil
	}))

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		_, err := tasks.Get(ctx, task.ID)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = tasks.GetForUpdate(ctx, task.ID)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "x", Schedule: weekly}, at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = tasks.Pause(ctx, task.ID, at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = tasks.Resume(ctx, pausedTask.ID)
		assert.ErrorIs(t, err, store.ErrNotFound)
		n, err := tasks.CountPaused(ctx)
		require.NoError(t, err)
		assert.Zero(t, n, "a deleted task is not counted paused")
		list, err := tasks.ListPaused(ctx)
		require.NoError(t, err)
		assert.Empty(t, list)
		open, err := occurrences.ListOpen(ctx)
		require.NoError(t, err)
		assert.Empty(t, open)
		return nil
	}))

	var deletedAt *time.Time
	var deletedBy *uuid.UUID
	require.NoError(t, d.admin.QueryRow(t.Context(), `SELECT deleted_at, deleted_by FROM tasks WHERE id = $1`, task.ID).Scan(&deletedAt, &deletedBy))
	require.NotNil(t, deletedAt, "the row is kept")
	assert.True(t, at.Equal(*deletedAt))
	assert.Equal(t, &member, deletedBy)
	var state string
	require.NoError(t, d.admin.QueryRow(t.Context(), `SELECT state FROM occurrences WHERE id = $1`, occ.ID).Scan(&state))
	assert.Equal(t, "discarded", state, "its history is kept")
}

func TestRemovingAMemberKeepsTheTasksTheyDeleted(t *testing.T) {
	d := newTenancyDB(t)
	hh, _ := d.household(t, "a@example.com")
	kim := d.addMember(t, hh, "Kim", "lime")
	task, occ := d.addRepeating(t, hh, store.TaskFields{Title: "t"})
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		require.NoError(t, NewOccurrenceRepository().Close(ctx, occ.ID, store.Action{State: schedule.Discarded, On: tomorrow, By: &kim, At: at}))
		return NewTaskRepository().Delete(ctx, task.ID, kim, at)
	}))

	_, err := d.admin.Exec(t.Context(), `DELETE FROM members WHERE id = $1`, kim)
	require.NoError(t, err)
	var deletedAt *time.Time
	var deletedBy *uuid.UUID
	require.NoError(t, d.admin.QueryRow(t.Context(), `SELECT deleted_at, deleted_by FROM tasks WHERE id = $1`, task.ID).Scan(&deletedAt, &deletedBy))
	assert.NotNil(t, deletedAt, "the task stays deleted")
	assert.Nil(t, deletedBy)
}

func TestOneHouseholdCannotPauseOrDeleteAnothersTasks(t *testing.T) {
	d := newTenancyDB(t)
	a, _ := d.household(t, "a@example.com")
	b, bMember := d.household(t, "b@example.com")
	task, _ := d.addRepeating(t, a, store.TaskFields{Title: "t"})
	tasks := NewTaskRepository()

	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		_, err := tasks.Pause(ctx, task.ID, at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = tasks.Resume(ctx, task.ID)
		assert.ErrorIs(t, err, store.ErrNotFound)
		assert.ErrorIs(t, tasks.Delete(ctx, task.ID, bMember, at), store.ErrNotFound)
		return nil
	}))
	var deletedAt *time.Time
	require.NoError(t, d.admin.QueryRow(t.Context(), `SELECT deleted_at FROM tasks WHERE id = $1`, task.ID).Scan(&deletedAt))
	assert.Nil(t, deletedAt)
}
