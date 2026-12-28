package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func (d testDB) setPlaces(t *testing.T, task, by uuid.UUID, places ...uuid.UUID) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error { return NewTaskRepository().SetPlaces(ctx, task, places, by, at) })
}

// placesAt is the ids of the places the task is at, in their order.
func (d testDB) placesAt(t *testing.T, task uuid.UUID) []uuid.UUID {
	t.Helper()
	ids := []uuid.UUID{}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		places, err := NewTaskRepository().PlacesOf(ctx, task)
		for _, p := range places {
			ids = append(ids, p.ID)
		}
		return err
	}))
	return ids
}

// placeLinks counts the links of the task to places, current and in all.
func (d testDB) placeLinks(t *testing.T, task uuid.UUID) []int {
	t.Helper()
	return []int{
		count(t, t.Context(), d.owner, `SELECT count(*) FROM task_places WHERE task_id = $1 AND deleted_at IS NULL`, task),
		count(t, t.Context(), d.owner, `SELECT count(*) FROM task_places WHERE task_id = $1`, task),
	}
}

func TestThePlacesATaskIsAt(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	a, b, c := d.addRoom(t, "A"), d.addRoom(t, "B"), d.addRoom(t, "C")
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate}, c.ID, a.ID)
	assert.Equal(t, []uuid.UUID{c.ID, a.ID}, d.placesAt(t, task.ID), "in the order given")

	// The same places in another order keep their links.
	require.NoError(t, d.setPlaces(t, task.ID, sam, a.ID, c.ID))
	assert.Equal(t, []uuid.UUID{a.ID, c.ID}, d.placesAt(t, task.ID))
	assert.Equal(t, []int{2, 2}, d.placeLinks(t, task.ID))

	// A new set marks the links that go.
	require.NoError(t, d.setPlaces(t, task.ID, sam, b.ID, a.ID))
	assert.Equal(t, []uuid.UUID{b.ID, a.ID}, d.placesAt(t, task.ID))
	assert.Equal(t, []int{2, 3}, d.placeLinks(t, task.ID))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM task_places WHERE place_id = $1 AND deleted_at = $2 AND deleted_by = $3`, c.ID, at, sam))

	// Refused as a whole.
	require.ErrorIs(t, d.setPlaces(t, task.ID, sam, c.ID, newID()), store.ErrTaskPlaceNotFound)
	assert.Equal(t, []uuid.UUID{b.ID, a.ID}, d.placesAt(t, task.ID))

	require.NoError(t, d.setPlaces(t, task.ID, sam))
	assert.Empty(t, d.placesAt(t, task.ID))
	require.NoError(t, d.setPlaces(t, task.ID, sam, c.ID), "a place taken away can be named again")

	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewTaskRepository().Delete(ctx, task.ID, sam, at) }))
	assert.Equal(t, []int{0, 4}, d.placeLinks(t, task.ID))
}

// The mark alone, on any of the three rows, is enough to hide a link.
func TestADeletedPlaceLinkIsNeitherFoundNorChanged(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	for _, table := range []string{"task_places", "tasks", "places"} {
		room := d.addRoom(t, table)
		task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate}, room.ID)
		var link uuid.UUID
		require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT id FROM task_places WHERE task_id = $1`, task.ID).Scan(&link))
		id := map[string]uuid.UUID{"task_places": link, "tasks": task.ID, "places": room.ID}[table]
		d.exec(t, `UPDATE `+table+` SET deleted_at = $2, deleted_by = $3 WHERE id = $1`, id, at, sam)

		assert.Empty(t, d.placesAt(t, task.ID), table)
		if table == "task_places" {
			d.staysAsItIs(t, table, link, func() {
				later := at.Add(time.Hour)
				require.NoError(t, d.in(t, func(ctx context.Context) error {
					if err := NewTaskRepository().SetPlaces(ctx, task.ID, nil, sam, later); err != nil {
						return err
					}
					if err := NewPlaceRepository().Delete(ctx, room.ID, sam, later); err != nil {
						return err
					}
					return NewTaskRepository().Delete(ctx, task.ID, sam, later)
				}))
			})
		}
	}
}

func TestRemovingAMemberClearsThePlaceLinksTheyTookAway(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	kim := d.addMember(t, "Kim", "lime")
	room := d.addRoom(t, "Room")
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate}, room.ID)
	require.NoError(t, d.setPlaces(t, task.ID, kim))
	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewMemberRepository().Delete(ctx, kim, sam, at) }))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM task_places WHERE deleted_at IS NOT NULL AND deleted_by IS NULL`))
}
