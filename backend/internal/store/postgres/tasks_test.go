package postgres

import (
	"context"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func newID() uuid.UUID { return uuid.Must(uuid.NewV7()) }

var (
	tomorrow = schedule.Date{Year: 2026, Month: time.December, Day: 6}
	noDate   = schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}
	onDay    = schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: tomorrow}}
	deadline = schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.Deadline, Date: tomorrow}}
)

// addTask creates a task with its open occurrence, as the service
// does, at the places in their order, and returns both.
func (d testDB) addTask(t *testing.T, f store.TaskFields, places ...uuid.UUID) (store.Task, store.Occurrence) {
	t.Helper()
	var task store.Task
	var occ store.Occurrence
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		tasks := NewTaskRepository()
		if err := tasks.Lock(ctx); err != nil {
			return err
		}
		var err error
		if task, err = tasks.Create(ctx, newID(), f, at); err != nil {
			return err
		}
		if err = tasks.SetPlaces(ctx, task.ID, places, uuid.Nil, at); err != nil {
			return err
		}
		if task.Places, err = tasks.PlacesOf(ctx, task.ID); err != nil {
			return err
		}
		occ, err = NewOccurrenceRepository().Open(ctx, newID(), task.ID, f.Schedule.OneOff.Date, at)
		return err
	}))
	return task, occ
}

// addMember adds a member.
func (d testDB) addMember(t *testing.T, name, colour string) uuid.UUID {
	t.Helper()
	id := newID()
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := NewMemberRepository().Create(ctx, store.NewMember{ID: id, Name: name, Colour: colour, Language: "en", CreatedAt: time.Now().Add(time.Minute)})
		return err
	}))
	return id
}

func TestTaskAndOccurrenceRepositories(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	room := d.addRoom(t, "Kitchen")
	tasks, occurrences := NewTaskRepository(), NewOccurrenceRepository()

	for _, s := range []schedule.Schedule{noDate, onDay, deadline} {
		task, occ := d.addTask(t, store.TaskFields{Title: "Bins", Notes: "Blue\nGreen", Schedule: s, AssigneeID: &member}, room.ID)
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			got, err := tasks.Get(ctx, task.ID)
			require.NoError(t, err)
			assert.Equal(t, task, got)
			assert.Equal(t, s, got.Schedule, "the schedule reads back as written")
			assert.Equal(t, "Blue\nGreen", got.Notes)
			assert.Equal(t, &member, got.AssigneeID)
			assert.Equal(t, []store.TaskPlace{{ID: room.ID, Name: "Kitchen", RoomID: room.ID}}, got.Places)

			o, err := occurrences.Get(ctx, occ.ID)
			require.NoError(t, err)
			assert.Equal(t, occ, o)
			assert.Equal(t, schedule.Open, o.State)
			assert.Equal(t, s.OneOff.Date, o.Due)
			assert.True(t, o.ActedOn.IsZero())
			assert.Nil(t, o.ActedBy)
			open, err := occurrences.GetOpen(ctx, task.ID)
			require.NoError(t, err)
			assert.Equal(t, occ, open)
			return nil
		}))
	}

	// Notes left empty are stored as none; an update replaces every field.
	task, occ := d.addTask(t, store.TaskFields{Title: "Plain", Schedule: noDate})
	assert.Empty(t, task.Notes)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		locked, err := tasks.GetForUpdate(ctx, task.ID)
		require.NoError(t, err)
		unplaced := task
		unplaced.Places = nil
		assert.Equal(t, unplaced, locked, "the lock does not read the places")
		updated, err := tasks.Update(ctx, task.ID, store.TaskFields{Title: "Renamed", Notes: "n", Schedule: deadline}, at.Add(time.Hour))
		require.NoError(t, err)
		assert.Empty(t, updated.Places, "an update leaves the places alone")
		locked, err = tasks.GetForUpdate(ctx, task.ID)
		require.NoError(t, err)
		assert.Empty(t, locked.Places, "a task with places is held without reading them")
		assert.Equal(t, "Renamed", updated.Title)
		assert.Equal(t, deadline, updated.Schedule)
		assert.True(t, at.Add(time.Hour).Equal(updated.UpdatedAt))
		assert.True(t, at.Equal(updated.CreatedAt))
		updated, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "Renamed", Schedule: noDate}, at.Add(2*time.Hour))
		require.NoError(t, err)
		assert.Empty(t, updated.Notes)
		got, err := tasks.Get(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, task.Places, got.Places)

		n, err := tasks.CountOpen(ctx)
		require.NoError(t, err)
		assert.Equal(t, 4, n)

		// Close, then bring back.
		acted := at.Add(3 * time.Hour)
		require.NoError(t, occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &member, At: acted}))
		closed, err := occurrences.Get(ctx, occ.ID)
		require.NoError(t, err)
		assert.Equal(t, schedule.Done, closed.State)
		assert.Equal(t, tomorrow, closed.ActedOn)
		assert.Equal(t, &member, closed.ActedBy)
		assert.True(t, acted.Equal(closed.ActedAt))
		assert.ErrorIs(t, occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Discarded, On: tomorrow, By: &member, At: acted}),
			store.ErrOccurrenceNotOpen, "only an open occurrence changes state")
		_, err = occurrences.GetOpen(ctx, task.ID)
		require.ErrorIs(t, err, store.ErrNotFound)
		n, err = tasks.CountOpen(ctx)
		require.NoError(t, err)
		assert.Equal(t, 3, n)

		require.NoError(t, occurrences.Reopen(ctx, occ.ID))
		back, err := occurrences.Get(ctx, occ.ID)
		require.NoError(t, err)
		assert.Equal(t, occ.ID, back.ID)
		assert.Equal(t, schedule.Open, back.State)
		assert.True(t, back.ActedOn.IsZero(), "the recorded action is cleared")
		assert.Nil(t, back.ActedBy)
		assert.True(t, back.ActedAt.IsZero())
		assert.ErrorIs(t, occurrences.Reopen(ctx, occ.ID), store.ErrOccurrenceNotOpen, "an open occurrence is not brought back")

		// The latest occurrence is the one created last.
		latest, err := occurrences.Latest(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, occ.ID, latest.ID, "the only one")
		require.NoError(t, occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &member, At: acted}))
		next, err := occurrences.Open(ctx, newID(), task.ID, schedule.Date{}, at.Add(4*time.Hour))
		require.NoError(t, err)
		latest, err = occurrences.Latest(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, next.ID, latest.ID)
		_, err = occurrences.Latest(ctx, newID())
		assert.ErrorIs(t, err, store.ErrNotFound)
		require.NoError(t, occurrences.Close(ctx, next.ID, store.Action{State: schedule.Done, On: tomorrow, By: &member, At: acted}))
		require.NoError(t, occurrences.Reopen(ctx, occ.ID))

		// A superseded one cannot be brought back.
		require.NoError(t, occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Superseded, On: tomorrow, By: &member, At: acted}))
		assert.ErrorIs(t, occurrences.Reopen(ctx, occ.ID), store.ErrOccurrenceNotOpen)
		return nil
	}))

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := occurrences.ListOpen(ctx)
		require.NoError(t, err)
		assert.Len(t, list, 3)
		for _, o := range list {
			assert.Equal(t, "Bins", o.Task.Title)
			assert.Empty(t, o.Task.Notes, "Now does not read the notes")
			require.NotNil(t, o.Assignee)
			assert.Equal(t, store.Member{ID: member, Name: "Sam", Colour: "magenta"}, *o.Assignee)
			assert.Equal(t, []store.TaskPlace{{ID: room.ID, Name: "Kitchen", RoomID: room.ID}}, o.Task.Places)
		}
		return nil
	}))
}

func TestATaskHasAtMostOneOpenOccurrence(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	task, occ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	occurrences := NewOccurrenceRepository()

	err := d.in(t, func(ctx context.Context) error {
		_, err := occurrences.Open(ctx, newID(), task.ID, schedule.Date{}, at)
		return err
	})
	assert.ErrorIs(t, err, store.ErrOpenOccurrenceExists)

	// Done, then a new one opened: the done one cannot come back beside it.
	var second store.Occurrence
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &member, At: at}); err != nil {
			return err
		}
		var err error
		second, err = occurrences.Open(ctx, newID(), task.ID, tomorrow, at)
		return err
	}))
	err = d.in(t, func(ctx context.Context) error { return occurrences.Reopen(ctx, occ.ID) })
	assert.ErrorIs(t, err, store.ErrOpenOccurrenceExists)

	// The rule holds for a writer that skips the repository.
	_, err = d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, created_at) VALUES ($1, $2, 'open', now())`, newID(), task.ID)
	assert.Equal(t, codeUniqueViolation, pgCode(err))
	assert.NotEqual(t, occ.ID, second.ID)
}

// A task names only a member that exists, and an occurrence only a
// task and a member that do: the database refuses any other id.
func TestATaskNamesOnlyWhatExists(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	task, occ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	tasks, occurrences := NewTaskRepository(), NewOccurrenceRepository()
	unknown := newID()
	fields := store.TaskFields{Title: "t", Schedule: noDate, AssigneeID: &unknown}
	err := d.in(t, func(ctx context.Context) error { _, err := tasks.Create(ctx, newID(), fields, at); return err })
	assert.ErrorIs(t, err, store.ErrMemberNotFound)
	err = d.in(t, func(ctx context.Context) error { _, err := tasks.Update(ctx, task.ID, fields, at); return err })
	assert.ErrorIs(t, err, store.ErrMemberNotFound)
	err = d.in(t, func(ctx context.Context) error {
		_, err := occurrences.Open(ctx, newID(), unknown, schedule.Date{}, at)
		return err
	})
	assert.Equal(t, "23503", pgCode(err), "no such task")
	err = d.in(t, func(ctx context.Context) error {
		return occurrences.Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &unknown, At: at})
	})
	assert.Equal(t, "23503", pgCode(err), "no such member")
}

// An occurrence that another one follows is never deleted: the database keeps
// what a link names.
func TestAnOccurrenceAnotherFollowsIsNeverDeleted(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	task, first := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	insert := func(follows uuid.UUID, state string) uuid.UUID {
		t.Helper()
		id := newID()
		var actedOn, actedAt any
		if state != "open" {
			actedOn, actedAt = "2026-12-06", at
		}
		_, err := d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, follows_id, acted_on, acted_at, created_at) VALUES ($1, $2, $3, $4, $5, $6, now())`,
			id, task.ID, state, follows, actedOn, actedAt)
		require.NoError(t, err)
		return id
	}
	_, err := d.owner.Exec(t.Context(), `UPDATE occurrences SET state = 'done', acted_on = '2026-12-06', acted_at = $2 WHERE id = $1`, first.ID, at)
	require.NoError(t, err)
	second := insert(first.ID, "done")
	third := insert(second, "open")

	_, err = d.app.Exec(t.Context(), `DELETE FROM occurrences WHERE id = $1`, second)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "occurrences_follows_fkey")

	var follows *uuid.UUID
	require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT follows_id FROM occurrences WHERE id = $1`, third).Scan(&follows))
	require.NotNil(t, follows)
	assert.Equal(t, second, *follows)
}

// An occurrence can only follow an occurrence of its own task: the database
// refuses a follower of another task's occurrence.
func TestAnOccurrenceCannotFollowAnotherTasksOccurrence(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	_, first := d.addTask(t, store.TaskFields{Title: "one", Schedule: noDate})
	other, _ := d.addTask(t, store.TaskFields{Title: "two", Schedule: noDate})

	_, err := d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, follows_id, acted_on, acted_at, created_at) VALUES ($1, $2, 'done', $3, '2026-12-06', $4, now())`,
		newID(), other.ID, first.ID, at)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "occurrences_follows_fkey")
}

func TestRemovingARoomLeavesItsTasksWithoutARoom(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	kitchen := d.addRoom(t, "Kitchen")
	hall := d.addRoom(t, "Hall")
	inKitchen, _ := d.addTask(t, store.TaskFields{Title: "k", Schedule: noDate, AssigneeID: &member}, kitchen.ID)
	inHall, _ := d.addTask(t, store.TaskFields{Title: "h", Schedule: noDate}, hall.ID)

	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewPlaceRepository().Delete(ctx, kitchen.ID, member, at) }))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		got, err := NewTaskRepository().Get(ctx, inKitchen.ID)
		require.NoError(t, err)
		assert.Empty(t, got.Places, "the room is taken off")
		assert.Equal(t, &member, got.AssigneeID)
		assert.Equal(t, "k", got.Title)
		got, err = NewTaskRepository().Get(ctx, inHall.ID)
		require.NoError(t, err)
		assert.Equal(t, inHall.Places, got.Places, "another room's tasks keep it")
		return nil
	}))
	err := d.in(t, func(ctx context.Context) error {
		return NewTaskRepository().SetPlaces(ctx, inHall.ID, []uuid.UUID{kitchen.ID}, member, at)
	})
	assert.ErrorIs(t, err, store.ErrTaskPlaceNotFound, "a retained room cannot be reassigned")
}

// Removing a member empties their assignments and anonymizes their actions.
func TestRemovingAMemberLeavesTheirTasksUnassigned(t *testing.T) {
	d := newTestDB(t)
	owner := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "lime")
	task, occ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate, AssigneeID: &kim})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewOccurrenceRepository().Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &kim, At: at})
	}))

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewMemberRepository().Delete(ctx, kim, owner, at)
	}))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		got, err := NewTaskRepository().Get(ctx, task.ID)
		require.NoError(t, err)
		assert.Nil(t, got.AssigneeID)
		o, err := NewOccurrenceRepository().Get(ctx, occ.ID)
		require.NoError(t, err)
		assert.Nil(t, o.ActedBy)
		assert.Equal(t, schedule.Done, o.State, "the record stays")
		members, err := NewMemberRepository().List(ctx)
		require.NoError(t, err)
		require.Len(t, members, 1)
		assert.Equal(t, owner, members[0].ID)
		return nil
	}))
}

func TestMembersAreListedOldestFirst(t *testing.T) {
	d := newTestDB(t)
	owner := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "lime")
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		members, err := NewMemberRepository().List(ctx)
		require.NoError(t, err)
		require.Len(t, members, 2)
		assert.Equal(t, owner, members[0].ID)
		assert.Equal(t, kim, members[1].ID)
		assert.Equal(t, "Kim", members[1].Name)
		assert.Equal(t, "lime", members[1].Colour)
		return nil
	}))
}

func TestTaskTableRules(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	insertTask := func(title string, notes *string, mode, date any) error {
		_, err := d.owner.Exec(t.Context(), `INSERT INTO tasks (id, title, notes, schedule_kind, one_off_mode, one_off_date, created_at, updated_at) VALUES ($1, $2, $3, 'one_off', $4, $5, now(), now())`,
			newID(), title, notes, mode, date)
		return err
	}
	empty := ""
	long := strings.Repeat("n", 2001)
	assert.Equal(t, "23514", pgCode(insertTask("", nil, "no_date", nil)), "a title has at least one character")
	assert.Equal(t, "23514", pgCode(insertTask(strings.Repeat("x", 121), nil, "no_date", nil)), "a title is at most 120 characters")
	assert.Equal(t, "23514", pgCode(insertTask("t", &empty, "no_date", nil)), "no notes is NULL, never empty")
	assert.Equal(t, "23514", pgCode(insertTask("t", &long, "no_date", nil)), "notes are at most 2000 characters")
	assert.Equal(t, "23514", pgCode(insertTask("t", nil, "no_date", "2026-12-06")), "no date has no date")
	assert.Equal(t, "23514", pgCode(insertTask("t", nil, "deadline", nil)), "a deadline has a date")
	assert.Equal(t, "23514", pgCode(insertTask("t", nil, "scheduled_day", nil)), "a scheduled day has a date")
	assert.Equal(t, "23514", pgCode(insertTask("t", nil, nil, nil)), "a one-off task has a mode")
	assert.Equal(t, "23514", pgCode(insertTask("t", nil, "sometime", nil)), "a known mode")
	assert.Equal(t, "23514", pgCode(insertTask("t", nil, "deadline", "infinity")), "a date is a real day")
	assert.Equal(t, "23514", pgCode(insertTask("t", nil, "scheduled_day", "-infinity")), "a date is a real day")
	require.NoError(t, insertTask(strings.Repeat("x", 120), &[]string{strings.Repeat("n", 2000)}[0], "scheduled_day", "2026-12-06"))

	insertOcc := func(state string, actedOn, actedAt any) error {
		_, err := d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, acted_on, acted_by, acted_at, created_at) VALUES ($1, $2, $3, $4, NULL, $5, now())`,
			newID(), task.ID, state, actedOn, actedAt)
		return err
	}
	assert.Equal(t, "23514", pgCode(insertOcc("lost", "2026-12-06", at)), "a known state")
	assert.Equal(t, "23514", pgCode(insertOcc("done", nil, at)), "a state change has its day")
	assert.Equal(t, "23514", pgCode(insertOcc("done", "2026-12-06", nil)), "a state change has its time")
	assert.Equal(t, "23514", pgCode(insertOcc("open", "2026-12-06", at)), "an open occurrence has no action")
	assert.Equal(t, "23514", pgCode(insertOcc("done", "infinity", at)), "the day of an action is a real day")
	assert.Equal(t, "23514", pgCode(insertOcc("discarded", "-infinity", at)), "the day of an action is a real day")
	_, err := d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, due, acted_on, acted_at, created_at) VALUES ($1, $2, 'expired', '2026-12-06', '2026-12-06', $3, now())`,
		newID(), task.ID, at)
	require.NoError(t, err, "nobody acts on an expired one")
	_, err = d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, acted_by, created_at) VALUES ($1, $2, 'open', $3, now())`, newID(), task.ID, member)
	assert.Equal(t, "23514", pgCode(err), "an open occurrence names nobody who acted")
	_, err = d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, due, acted_on, acted_by, acted_at, created_at) VALUES ($1, $2, 'expired', '2026-12-06', '2026-12-06', $3, $4, now())`,
		newID(), task.ID, member, at)
	assert.Equal(t, "23514", pgCode(err), "an expired occurrence names nobody: the day passing expired it")
	_, err = d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, acted_on, acted_by, acted_at, created_at) VALUES ($1, $2, 'done', '2026-12-06', $3, $4, now())`,
		newID(), task.ID, member, at)
	require.NoError(t, err, "a done occurrence names who did it")
	for _, due := range []string{"infinity", "-infinity"} {
		_, err = d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, due, created_at) VALUES ($1, $2, 'expired', $3, now())`, newID(), task.ID, due)
		assert.Equal(t, "23514", pgCode(err), "an occurrence's date is a real day: "+due)
	}
}

func TestRepeatingTaskTableRules(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	task, first := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	insertTask := func(kind, mode, date, every, unit, firstDue, end any) error {
		_, err := d.owner.Exec(t.Context(), `INSERT INTO tasks (id, title, schedule_kind, one_off_mode, one_off_date,
			after_completion_every, after_completion_unit, after_completion_first_due, schedule_end, created_at, updated_at) VALUES ($1, 't', $2, $3, $4, $5, $6, $7, $8, now(), now())`,
			newID(), kind, mode, date, every, unit, firstDue, end)
		return err
	}
	const ac = "after_completion"
	require.NoError(t, insertTask(ac, nil, nil, 1, "months", "2026-12-06", nil), "a repeating task without end")
	require.NoError(t, insertTask(ac, nil, nil, 999, "days", "2026-12-06", "2026-12-06"), "an end date on the first due date")
	assert.Equal(t, "23514", pgCode(insertTask("calendar", nil, nil, 1, "months", "2026-12-06", nil)), "a known kind")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, nil, "months", "2026-12-06", nil)), "the rule has its count")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 1, nil, "2026-12-06", nil)), "the rule has its unit")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 1, "months", nil, nil)), "the rule has its first due date")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 0, "months", "2026-12-06", nil)), "every 1 at least")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 1000, "months", "2026-12-06", nil)), "every 999 at most")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 1, "fortnights", "2026-12-06", nil)), "a known unit")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 1, "months", "infinity", nil)), "a first due date is a real day")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 1, "months", "2026-12-06", "infinity")), "an end date is a real day")
	assert.Equal(t, "23514", pgCode(insertTask(ac, nil, nil, 1, "months", "2026-12-06", "2026-12-05")), "an end date is not before the first due date")
	assert.Equal(t, "23514", pgCode(insertTask(ac, "no_date", nil, 1, "months", "2026-12-06", nil)), "no one-off columns on a repeating task")
	assert.Equal(t, "23514", pgCode(insertTask("one_off", "no_date", nil, 1, "months", "2026-12-06", nil)), "no rule on a one-off task")
	assert.Equal(t, "23514", pgCode(insertTask("one_off", "no_date", nil, nil, nil, nil, "2026-12-06")), "no end date on a one-off task")

	// An occurrence follows another that exists, never itself, and
	// an action sets at most one.
	self := newID()
	_, err := d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, follows_id, acted_on, acted_at, created_at) VALUES ($1, $2, 'done', $1, '2026-12-06', $3, now())`,
		self, task.ID, at)
	assert.Equal(t, "23514", pgCode(err), "an occurrence does not follow itself")
	insertNext := func(follows uuid.UUID) error {
		_, err := d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, follows_id, acted_on, acted_at, created_at) VALUES ($1, $2, 'done', $3, '2026-12-06', $4, now())`,
			newID(), task.ID, follows, at)
		return err
	}
	assert.Equal(t, "23503", pgCode(insertNext(newID())), "the occurrence followed exists")
	require.NoError(t, insertNext(first.ID))
	assert.Equal(t, codeUniqueViolation, pgCode(insertNext(first.ID)), "an action sets one next occurrence")
}

// Two transactions close the same occurrence at once: exactly one does.
func TestRacingClosesChangeTheOccurrenceOnce(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	_, occ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	const n = 8
	errs := make(chan error, n)
	var wg sync.WaitGroup
	for i := range n {
		state := schedule.Done
		if i%2 == 1 {
			state = schedule.Discarded
		}
		wg.Go(func() {
			errs <- d.in(t, func(ctx context.Context) error {
				return NewOccurrenceRepository().Close(ctx, occ.ID, store.Action{State: state, On: tomorrow, By: &member, At: at})
			})
		})
	}
	wg.Wait()
	close(errs)
	ok := 0
	for err := range errs {
		if err == nil {
			ok++
			continue
		}
		assert.ErrorIs(t, err, store.ErrOccurrenceNotOpen)
	}
	assert.Equal(t, 1, ok)
}

// The lock on the open tasks is bounded: a request that cannot have it in
// time is told the tasks are busy.
func TestTheTaskLockIsBounded(t *testing.T) {
	d := newTestDB(t)
	release := heldTx(t, NewTransactor(d.app).Do, NewTaskRepository().Lock)
	short := &TaskRepository{lockWait: 100 * time.Millisecond}
	assert.ErrorIs(t, d.in(t, short.Lock), store.ErrTasksBusy)
	require.NoError(t, release())
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := short.Lock(ctx); err != nil {
			return err
		}
		// The bound is put back once the lock is held.
		var timeout string
		require.NoError(t, txOf(ctx).QueryRow(ctx, `SELECT current_setting('lock_timeout')`).Scan(&timeout))
		assert.Equal(t, "0", timeout)
		return nil
	}))
}

// A task that repeats after completion is written and read back whole, by
// every read, and an edit to another kind empties its columns.
func TestRepeatingTasksAreStored(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	tasks, occurrences := NewTaskRepository(), NewOccurrenceRepository()
	monthly := schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
		Interval: schedule.Interval{Every: 3, Unit: schedule.Months}, FirstDue: tomorrow,
	}}
	ending := monthly
	ending.AfterCompletion.End = schedule.Date{Year: 2027, Month: time.June, Day: 30}
	ending.AfterCompletion.Interval = schedule.Interval{Every: 999, Unit: schedule.Days}

	var task store.Task
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		task, err = tasks.Create(ctx, newID(), store.TaskFields{Title: "Filter", Schedule: monthly}, at)
		require.NoError(t, err)
		assert.Equal(t, monthly, task.Schedule)
		got, err := tasks.Get(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, monthly, got.Schedule)
		for _, unit := range []schedule.Unit{schedule.Days, schedule.Weeks, schedule.Years} {
			s := ending
			s.AfterCompletion.Interval.Unit = unit
			got, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "Filter", Schedule: s}, at)
			require.NoError(t, err)
			assert.Equal(t, s, got.Schedule, unit.String())
		}
		got, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "Filter", Schedule: ending}, at)
		require.NoError(t, err)
		assert.Equal(t, ending, got.Schedule, "with its end date")
		_, err = occurrences.Open(ctx, newID(), task.ID, tomorrow, at)
		return err
	}))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := occurrences.ListOpen(ctx)
		require.NoError(t, err)
		require.Len(t, list, 1)
		assert.Equal(t, ending, list[0].Task.Schedule, "Now reads the schedule too")
		got, err := tasks.GetForUpdate(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, ending, got.Schedule)

		// To one-off and back: the other kind's columns are emptied, or the
		// table's checks would refuse the row.
		got, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "Filter", Schedule: noDate}, at)
		require.NoError(t, err)
		assert.Equal(t, noDate, got.Schedule)
		got, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "Filter", Schedule: monthly, AssigneeID: &member}, at)
		require.NoError(t, err)
		assert.Equal(t, monthly, got.Schedule)

		_, err = tasks.Create(ctx, newID(), store.TaskFields{Title: "x", Schedule: schedule.Schedule{Kind: schedule.CalendarKind}}, at)
		assert.ErrorIs(t, err, errUnstorableSchedule, "a calendar schedule without its rule cannot be stored")
		return nil
	}))
}

// The next occurrence an action set is found by the one it follows, and
// only an open one is taken back.
func TestTheNextOccurrenceIsFoundAndTakenBack(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	task, first := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	occurrences := NewOccurrenceRepository()
	next := schedule.Date{Year: 2026, Month: time.December, Day: 13}

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := occurrences.Following(ctx, first.ID)
		require.ErrorIs(t, err, store.ErrNotFound, "nothing follows yet")
		require.NoError(t, occurrences.Close(ctx, first.ID, store.Action{State: schedule.Done, On: tomorrow, By: &member, At: at}))
		opened, err := occurrences.OpenNext(ctx, newID(), task.ID, first.ID, next, at.Add(time.Second))
		require.NoError(t, err)
		require.NotNil(t, opened.FollowsID)
		assert.Equal(t, first.ID, *opened.FollowsID)
		assert.Equal(t, next, opened.Due)
		assert.Nil(t, first.FollowsID, "a task's first occurrence follows none")

		found, err := occurrences.Following(ctx, first.ID)
		require.NoError(t, err)
		assert.Equal(t, opened, found)
		latest, err := occurrences.Latest(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, opened.ID, latest.ID)

		assert.ErrorIs(t, occurrences.DeleteNext(ctx, first.ID), store.ErrOccurrenceNotOpen, "a task's first occurrence is never removed")
		require.NoError(t, occurrences.DeleteNext(ctx, opened.ID))
		_, err = occurrences.Get(ctx, opened.ID)
		require.ErrorIs(t, err, store.ErrNotFound, "removed, not kept")
		_, err = occurrences.Following(ctx, first.ID)
		require.ErrorIs(t, err, store.ErrNotFound)
		require.NoError(t, occurrences.Reopen(ctx, first.ID))

		// A next occurrence that was handled stays.
		require.NoError(t, occurrences.Close(ctx, first.ID, store.Action{State: schedule.Discarded, On: tomorrow, By: &member, At: at}))
		again, err := occurrences.OpenNext(ctx, newID(), task.ID, first.ID, next, at.Add(2*time.Second))
		require.NoError(t, err)
		require.NoError(t, occurrences.Close(ctx, again.ID, store.Action{State: schedule.Done, On: tomorrow, By: &member, At: at}))
		assert.ErrorIs(t, occurrences.DeleteNext(ctx, again.ID), store.ErrOccurrenceNotOpen)
		return nil
	}))

	// One open occurrence per task still (the statement fails, so in a
	// transaction of its own).
	err := d.in(t, func(ctx context.Context) error {
		require.NoError(t, occurrences.Reopen(ctx, first.ID))
		_, err := occurrences.OpenNext(ctx, newID(), task.ID, first.ID, next, at)
		return err
	})
	require.ErrorIs(t, err, store.ErrOpenOccurrenceExists)
}
