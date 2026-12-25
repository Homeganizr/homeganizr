package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func (d testDB) setItems(t *testing.T, task, by uuid.UUID, items ...uuid.UUID) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error { return NewTaskRepository().SetItems(ctx, task, items, by, at) })
}

func (d testDB) itemsOf(t *testing.T, task uuid.UUID) []string {
	t.Helper()
	names := []string{}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		items, err := NewItemRepository().ListOfTask(ctx, task)
		for _, item := range items {
			names = append(names, item.Name)
		}
		return err
	}))
	return names
}

func (d testDB) naming(t *testing.T, item uuid.UUID) []uuid.UUID {
	t.Helper()
	var tasks []uuid.UUID
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		tasks, err = NewTaskRepository().ListNaming(ctx, item)
		return err
	}))
	return tasks
}

// links counts the links of the task, current and in all.
func (d testDB) links(t *testing.T, task uuid.UUID) (current, all int) {
	t.Helper()
	return count(t, t.Context(), d.owner, `SELECT count(*) FROM task_items WHERE task_id = $1 AND deleted_at IS NULL`, task),
		count(t, t.Context(), d.owner, `SELECT count(*) FROM task_items WHERE task_id = $1`, task)
}

func (d testDB) keyedItem(t *testing.T, name, key string) store.Item {
	t.Helper()
	item := store.Item{ID: newID(), PlaceID: d.home(t), Name: name, NameKey: key, Notes: "n", Quantity: number(1), Minimum: number(2), ExpiresOn: tomorrow}
	require.NoError(t, d.in(t, func(ctx context.Context) error { _, err := NewItemRepository().Create(ctx, item, at); return err }))
	return item
}

func TestTheItemsATaskNames(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	a, b, c := d.keyedItem(t, "Ab", "ab"), d.keyedItem(t, "\u00c9a", "ea"), d.keyedItem(t, "Z", "z")
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	other, _ := d.addTask(t, store.TaskFields{Title: "u", Schedule: noDate})

	require.NoError(t, d.setItems(t, task.ID, sam, c.ID, a.ID))
	require.NoError(t, d.setItems(t, other.ID, sam, a.ID))
	assert.Equal(t, []string{"Ab", "Z"}, d.itemsOf(t, task.ID), "by name")
	assert.ElementsMatch(t, []uuid.UUID{task.ID, other.ID}, d.naming(t, a.ID))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		items, err := NewItemRepository().ListOfTask(ctx, other.ID)
		want := a
		want.Notes, want.NameKey = "", ""
		assert.Equal(t, []store.Item{want}, items)
		return err
	}))

	// A new set keeps the links that stay, and marks those that go.
	require.NoError(t, d.setItems(t, task.ID, sam, a.ID, b.ID))
	assert.Equal(t, []string{"Ab", "\u00c9a"}, d.itemsOf(t, task.ID))
	current, all := d.links(t, task.ID)
	assert.Equal(t, []int{2, 3}, []int{current, all})
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM task_items WHERE item_id = $1 AND deleted_at = $2 AND deleted_by = $3`, c.ID, at, sam))

	// Refused as a whole.
	require.ErrorIs(t, d.setItems(t, task.ID, sam, c.ID, newID()), store.ErrTaskItemNotFound)
	assert.Equal(t, []string{"Ab", "\u00c9a"}, d.itemsOf(t, task.ID))

	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewItemRepository().Delete(ctx, a.ID, sam, at) }))
	assert.Equal(t, []string{"\u00c9a"}, d.itemsOf(t, task.ID))
	assert.Empty(t, d.itemsOf(t, other.ID))
	assert.Empty(t, d.naming(t, a.ID))
	require.ErrorIs(t, d.setItems(t, task.ID, sam, a.ID), store.ErrTaskItemNotFound)

	require.NoError(t, d.setItems(t, task.ID, sam))
	assert.Empty(t, d.itemsOf(t, task.ID))
	require.NoError(t, d.setItems(t, task.ID, sam, b.ID), "an item taken away can be named again")

	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewTaskRepository().Delete(ctx, task.ID, sam, at) }))
	current, all = d.links(t, task.ID)
	assert.Equal(t, []int{0, 4}, []int{current, all})
	assert.Empty(t, d.naming(t, b.ID))
}

// Only a task that is paused or has something to do is found from its item.
func TestATaskThatHasEndedIsNotFoundFromItsItem(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	item := d.addItem(t, d.home(t), "Filter")
	open, _ := d.addTask(t, store.TaskFields{Title: "open", Schedule: noDate})
	ended, endedOcc := d.addTask(t, store.TaskFields{Title: "ended", Schedule: noDate})
	paused, pausedOcc := d.addRepeating(t, store.TaskFields{Title: "paused"})
	for _, task := range []uuid.UUID{open.ID, ended.ID, paused.ID} {
		require.NoError(t, d.setItems(t, task, sam, item.ID))
	}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		for _, occ := range []uuid.UUID{endedOcc.ID, pausedOcc.ID} {
			if err := NewOccurrenceRepository().Close(ctx, occ, store.Action{State: schedule.Done, On: tomorrow, By: &sam, At: at}); err != nil {
				return err
			}
		}
		_, err := NewTaskRepository().Pause(ctx, paused.ID, at)
		return err
	}))
	assert.ElementsMatch(t, []uuid.UUID{open.ID, paused.ID}, d.naming(t, item.ID))
}

// The mark alone, on any of the three rows, is enough to hide a link.
func TestADeletedLinkIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	for _, table := range []string{"task_items", "tasks", "items"} {
		item := d.addItem(t, d.home(t), "Filter")
		task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
		require.NoError(t, d.setItems(t, task.ID, sam, item.ID))
		var link uuid.UUID
		require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT id FROM task_items WHERE task_id = $1`, task.ID).Scan(&link))
		id := map[string]uuid.UUID{"task_items": link, "tasks": task.ID, "items": item.ID}[table]
		d.exec(t, `UPDATE `+table+` SET deleted_at = $2, deleted_by = $3 WHERE id = $1`, id, at, sam)

		assert.Empty(t, d.itemsOf(t, task.ID), table)
		assert.Empty(t, d.naming(t, item.ID), table)
		if table == "task_items" {
			d.staysAsItIs(t, table, link, func() {
				later := at.Add(time.Hour)
				require.NoError(t, d.in(t, func(ctx context.Context) error {
					if err := NewTaskRepository().SetItems(ctx, task.ID, nil, sam, later); err != nil {
						return err
					}
					if err := NewItemRepository().Delete(ctx, item.ID, sam, later); err != nil {
						return err
					}
					return NewTaskRepository().Delete(ctx, task.ID, sam, later)
				}))
			})
		}
	}
}

// A removed member leaves the links they took away, as the tasks they
// deleted.
func TestRemovingAMemberClearsTheLinksTheyTookAway(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	kim := d.addMember(t, "Kim", "lime")
	item := d.addItem(t, d.home(t), "Filter")
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate})
	require.NoError(t, d.setItems(t, task.ID, kim, item.ID))
	require.NoError(t, d.setItems(t, task.ID, kim))
	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewMemberRepository().Delete(ctx, kim, sam, at) }))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM task_items WHERE deleted_at IS NOT NULL AND deleted_by IS NULL`))
}
