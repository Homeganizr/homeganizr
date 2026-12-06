package postgres

import (
	"context"
	"fmt"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// addRoom adds a room named name to hh, in its own transaction, under the
// household's lock as the service does.
func (d tenancyDB) addRoom(t *testing.T, hh uuid.UUID, name string) store.Room {
	t.Helper()
	var room store.Room
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		rooms := NewRoomRepository()
		if err := rooms.Lock(ctx); err != nil {
			return err
		}
		var err error
		room, err = rooms.Create(ctx, store.NewRoom{ID: uuid.Must(uuid.NewV7()), Name: name, CreatedAt: at})
		return err
	}))
	return room
}

func (d tenancyDB) roomNames(t *testing.T, hh uuid.UUID) []string {
	t.Helper()
	var names []string
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		list, err := NewRoomRepository().List(ctx)
		for _, r := range list {
			names = append(names, r.Name)
		}
		return err
	}))
	return names
}

func TestRoomRepositoryKeepsTheOrder(t *testing.T) {
	d := newTenancyDB(t)
	hh, _ := d.household(t, "a@example.com")
	rooms := NewRoomRepository()

	assert.Empty(t, d.roomNames(t, hh))
	kitchen := d.addRoom(t, hh, "Kitchen")
	hall := d.addRoom(t, hh, "Hall")
	garage := d.addRoom(t, hh, "Garage")
	assert.Equal(t, hh, kitchen.HouseholdID)
	assert.Equal(t, []string{"Kitchen", "Hall", "Garage"}, d.roomNames(t, hh), "a new room goes last")

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		return rooms.Reorder(ctx, []uuid.UUID{garage.ID, kitchen.ID, hall.ID}, at.Add(time.Minute))
	}))
	assert.Equal(t, []string{"Garage", "Kitchen", "Hall"}, d.roomNames(t, hh))

	// Removing the first room leaves the others in order; a new room still
	// goes last.
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return rooms.Delete(ctx, garage.ID) }))
	d.addRoom(t, hh, "Attic")
	assert.Equal(t, []string{"Kitchen", "Hall", "Attic"}, d.roomNames(t, hh))

	// Putting the rooms in the order they already have changes nothing, not
	// even their updated_at.
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		before, err := rooms.List(ctx)
		require.NoError(t, err)
		// (The places left a gap when a room was removed; the first reorder
		// closes it.)
		require.NoError(t, rooms.Reorder(ctx, []uuid.UUID{before[0].ID, before[1].ID, before[2].ID}, at.Add(time.Hour)))
		before, err = rooms.List(ctx)
		require.NoError(t, err)
		require.NoError(t, rooms.Reorder(ctx, []uuid.UUID{before[0].ID, before[1].ID, before[2].ID}, at.Add(2*time.Hour)))
		after, err := rooms.List(ctx)
		require.NoError(t, err)
		assert.Equal(t, before, after)
		return nil
	}))
}

func TestRoomNamesAreUniqueIgnoringCase(t *testing.T) {
	d := newTenancyDB(t)
	a, _ := d.household(t, "a@example.com")
	b, _ := d.household(t, "b@example.com")
	rooms := NewRoomRepository()
	kitchen := d.addRoom(t, a, "Kitchen")
	hall := d.addRoom(t, a, "Hall")

	err := d.inHousehold(t, a, func(ctx context.Context) error {
		_, err := rooms.Create(ctx, store.NewRoom{ID: uuid.Must(uuid.NewV7()), Name: "KITCHEN", CreatedAt: at})
		return err
	})
	assert.ErrorIs(t, err, store.ErrRoomNameTaken)
	err = d.inHousehold(t, a, func(ctx context.Context) error {
		_, err := rooms.Rename(ctx, hall.ID, "kitchen", at)
		return err
	})
	assert.ErrorIs(t, err, store.ErrRoomNameTaken)

	// A room may take its own name in another case.
	require.NoError(t, d.inHousehold(t, a, func(ctx context.Context) error {
		r, err := rooms.Rename(ctx, kitchen.ID, "kitchen", at.Add(time.Hour))
		require.NoError(t, err)
		assert.Equal(t, "kitchen", r.Name)
		assert.True(t, at.Add(time.Hour).Equal(r.UpdatedAt))
		return nil
	}))
	// Another household may use the same name.
	d.addRoom(t, b, "Kitchen")
	assert.Equal(t, []string{"kitchen", "Hall"}, d.roomNames(t, a))
}

func TestOneHouseholdCannotReachAnothersRooms(t *testing.T) {
	d := newTenancyDB(t)
	a, _ := d.household(t, "a@example.com")
	b, _ := d.household(t, "b@example.com")
	rooms := NewRoomRepository()
	kitchen := d.addRoom(t, a, "Kitchen")
	hall := d.addRoom(t, a, "Hall")
	mine := d.addRoom(t, b, "Mine")

	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		list, err := rooms.List(ctx)
		require.NoError(t, err)
		assert.Equal(t, []store.Room{mine}, list, "b sees only its own room")

		_, err = rooms.Rename(ctx, kitchen.ID, "Stolen", at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		assert.ErrorIs(t, rooms.Delete(ctx, kitchen.ID), store.ErrNotFound)
		// A reorder naming a's rooms moves nothing.
		require.NoError(t, rooms.Reorder(ctx, []uuid.UUID{hall.ID, kitchen.ID, mine.ID}, at.Add(time.Hour)))
		return nil
	}))
	assert.Equal(t, []string{"Kitchen", "Hall"}, d.roomNames(t, a))
	assert.Equal(t, []string{"Mine"}, d.roomNames(t, b))
}

func TestRoomsAreHiddenWithoutATenant(t *testing.T) {
	d := newTenancyDB(t)
	a, _ := d.household(t, "a@example.com")
	d.addRoom(t, a, "Kitchen")

	// The application role, on a connection that names no household, sees no
	// row and cannot add one.
	var n int
	require.NoError(t, d.app.QueryRow(t.Context(), `SELECT count(*) FROM rooms`).Scan(&n))
	assert.Zero(t, n)
	_, err := d.app.Exec(t.Context(), `INSERT INTO rooms (id, household_id, name, position) VALUES ($1, $2, 'Sneaky', 9)`, uuid.Must(uuid.NewV7()), a)
	assert.Equal(t, "42501", pgCode(err), "row-level security refuses the row")
	_, err = d.app.Exec(t.Context(), `DELETE FROM rooms`)
	require.NoError(t, err)
	require.NoError(t, d.admin.QueryRow(t.Context(), `SELECT count(*) FROM rooms`).Scan(&n))
	assert.Equal(t, 1, n, "the delete reached no row")

	// A household's transaction cannot write a row for another household.
	b, _ := d.household(t, "b@example.com")
	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		tx, err := householdTx(ctx)
		require.NoError(t, err)
		_, err = tx.Exec(ctx, `SAVEPOINT s`)
		require.NoError(t, err)
		_, err = tx.Exec(ctx, `INSERT INTO rooms (id, household_id, name, position) VALUES ($1, $2, 'Sneaky', 9)`, uuid.Must(uuid.NewV7()), a)
		assert.Equal(t, "42501", pgCode(err))
		_, err = tx.Exec(ctx, `ROLLBACK TO SAVEPOINT s`)
		return err
	}))
	// Row-level security is on and forced.
	var enabled, forced bool
	require.NoError(t, d.admin.QueryRow(t.Context(), `SELECT relrowsecurity, relforcerowsecurity FROM pg_class WHERE relname = 'rooms'`).Scan(&enabled, &forced))
	assert.True(t, enabled)
	assert.True(t, forced)
}

func TestRoomRepositoryRefusesOutsideAHouseholdTransaction(t *testing.T) {
	d := newTenancyDB(t)
	rooms := NewRoomRepository()
	_, err := rooms.List(t.Context())
	assert.ErrorIs(t, err, ErrNoTransaction)
	err = d.inIdentity(t, func(ctx context.Context) error { return rooms.Lock(ctx) })
	assert.ErrorIs(t, err, ErrNotHouseholdTransaction)
}

func TestRoomTableRules(t *testing.T) {
	d := newTenancyDB(t)
	a, _ := d.household(t, "a@example.com")
	d.addRoom(t, a, "Kitchen")
	insert := func(name string, position int) error {
		_, err := d.admin.Exec(t.Context(), `INSERT INTO rooms (id, household_id, name, position) VALUES ($1, $2, $3, $4)`, uuid.Must(uuid.NewV7()), a, name, position)
		return err
	}
	assert.Equal(t, "23514", pgCode(insert("", 5)), "a name has at least one character")
	assert.Equal(t, "23514", pgCode(insert(strings.Repeat("x", 41), 5)), "a name is at most 40 characters")
	assert.Equal(t, "23514", pgCode(insert("Other", -1)), "a position is not negative")
	assert.Equal(t, "23505", pgCode(insert("Other", 0)), "two rooms cannot share a place")
	assert.Equal(t, "23505", pgCode(insert("kitchen", 5)), "the name is unique ignoring case, even for a writer that skips the repository")
	require.NoError(t, insert("Other", 5))
}

// Rooms are added while others are added and removed: every room keeps its
// own place, none is lost, and no two share one.
func TestRoomsAddedAtOnceKeepDistinctPlaces(t *testing.T) {
	d := newTenancyDB(t)
	hh, _ := d.household(t, "a@example.com")
	const n = 24
	var wg sync.WaitGroup
	errs := make(chan error, n)
	for i := range n {
		wg.Go(func() {
			errs <- d.inHousehold(t, hh, func(ctx context.Context) error {
				rooms := NewRoomRepository()
				if err := rooms.Lock(ctx); err != nil {
					return err
				}
				_, err := rooms.Create(ctx, store.NewRoom{ID: uuid.Must(uuid.NewV7()), Name: fmt.Sprintf("Room %d", i), CreatedAt: at})
				return err
			})
		})
	}
	wg.Wait()
	close(errs)
	for err := range errs {
		require.NoError(t, err)
	}
	rows, err := d.admin.Query(t.Context(), `SELECT position FROM rooms WHERE household_id = $1 ORDER BY position`, hh)
	require.NoError(t, err)
	positions, err := pgx.CollectRows(rows, pgx.RowTo[int])
	require.NoError(t, err)
	want := make([]int, n)
	for i := range want {
		want[i] = i
	}
	assert.Equal(t, want, positions)
}

func TestTheRoomLockIsPerHousehold(t *testing.T) {
	d := newTenancyDB(t)
	a, _ := d.household(t, "a@example.com")
	b, _ := d.household(t, "b@example.com")
	rooms := NewRoomRepository()
	held := make(chan struct{})
	release := make(chan struct{})
	done := make(chan error, 1)
	go func() {
		done <- NewTransactor(d.app).Do(tenant.With(t.Context(), a), func(ctx context.Context) error {
			if err := rooms.Lock(ctx); err != nil {
				return err
			}
			close(held)
			<-release
			return nil
		})
	}()
	<-held
	// Another household is not made to wait.
	d.addRoom(t, b, "Kitchen")
	close(release)
	require.NoError(t, <-done)
}
