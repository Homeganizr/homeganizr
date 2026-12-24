package postgres

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// home is the id of Home.
func (d testDB) home(t *testing.T) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT id FROM places WHERE parent_id IS NULL`).Scan(&id))
	return id
}

// addPlace adds a place named name inside parent, in its own transaction,
// under the places lock as the service does.
func (d testDB) addPlace(t *testing.T, parent uuid.UUID, name string) store.Place {
	t.Helper()
	var place store.Place
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		places := NewPlaceRepository()
		if err := places.Lock(ctx); err != nil {
			return err
		}
		var err error
		place, err = places.Create(ctx, newPlace(parent, name))
		return err
	}))
	return place
}

func newPlace(parent uuid.UUID, name string) store.NewPlace {
	return store.NewPlace{ID: newID(), ParentID: parent, Name: name, NameKey: strings.ToLower(name), CreatedAt: at}
}

// addRoom adds a place directly under Home.
func (d testDB) addRoom(t *testing.T, name string) store.Place {
	t.Helper()
	return d.addPlace(t, d.home(t), name)
}

// names lists the places directly inside parent, in their order.
func (d testDB) names(t *testing.T, parent uuid.UUID) []string {
	t.Helper()
	var names []string
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := NewPlaceRepository().List(ctx)
		for _, p := range list {
			if p.ParentID != nil && *p.ParentID == parent {
				names = append(names, p.Name)
			}
		}
		return err
	}))
	return names
}

func (d testDB) roomNames(t *testing.T) []string {
	t.Helper()
	return d.names(t, d.home(t))
}

func TestPlaceRepositoryKeepsTheOrder(t *testing.T) {
	d := newTestDB(t)
	actor := d.household(t, "a@example.com")
	places := NewPlaceRepository()
	home := d.home(t)

	assert.Empty(t, d.roomNames(t))
	kitchen := d.addRoom(t, "Kitchen")
	hall := d.addRoom(t, "Hall")
	garage := d.addRoom(t, "Garage")
	assert.Equal(t, []string{"Kitchen", "Hall", "Garage"}, d.roomNames(t), "a new room goes last")

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return places.Reorder(ctx, home, []uuid.UUID{garage.ID, kitchen.ID, hall.ID}, at.Add(time.Minute))
	}))
	assert.Equal(t, []string{"Garage", "Kitchen", "Hall"}, d.roomNames(t))

	// Removing the first room leaves the others in order; a new room still
	// goes last.
	require.NoError(t, d.in(t, func(ctx context.Context) error { return places.Delete(ctx, garage.ID, actor, at) }))
	d.addRoom(t, "Attic")
	assert.Equal(t, []string{"Kitchen", "Hall", "Attic"}, d.roomNames(t))

	// Putting the rooms in the order they already have changes nothing, not
	// even their updated_at.
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		before, err := places.List(ctx)
		require.NoError(t, err)
		var rooms []uuid.UUID
		for _, p := range before {
			if p.ParentID != nil {
				rooms = append(rooms, p.ID)
			}
		}
		// (The places left a gap when a room was removed; the first reorder
		// closes it.)
		require.NoError(t, places.Reorder(ctx, home, rooms, at.Add(time.Hour)))
		before, err = places.List(ctx)
		require.NoError(t, err)
		require.NoError(t, places.Reorder(ctx, home, rooms, at.Add(2*time.Hour)))
		after, err := places.List(ctx)
		require.NoError(t, err)
		assert.Equal(t, before, after)
		return nil
	}))
}

func TestPlaceNamesAreUniqueIgnoringCase(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	places := NewPlaceRepository()
	kitchen := d.addRoom(t, "Kitchen")
	hall := d.addRoom(t, "Hall")

	home := d.home(t)
	err := d.in(t, func(ctx context.Context) error {
		_, err := places.Create(ctx, newPlace(home, "KITCHEN"))
		return err
	})
	assert.ErrorIs(t, err, store.ErrPlaceNameTaken)
	err = d.in(t, func(ctx context.Context) error {
		_, err := places.Rename(ctx, hall.ID, "kitchen", "kitchen", at)
		return err
	})
	assert.ErrorIs(t, err, store.ErrPlaceNameTaken)

	// A room may take its own name in another case.
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		r, err := places.Rename(ctx, kitchen.ID, "kitchen", "kitchen", at.Add(time.Hour))
		require.NoError(t, err)
		assert.Equal(t, "kitchen", r.Name)
		assert.True(t, at.Add(time.Hour).Equal(r.UpdatedAt))
		return nil
	}))
	assert.Equal(t, []string{"kitchen", "Hall"}, d.roomNames(t))
}

func TestPlaceTableRules(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	d.addRoom(t, "Kitchen")
	home := d.home(t)
	insert := func(name string, position int) error {
		_, err := d.owner.Exec(t.Context(), `INSERT INTO places (id, parent_id, name, name_key, position, created_at, updated_at) VALUES ($1, $2, $3, $4, $5, now(), now())`, uuid.Must(uuid.NewV7()), home, name, strings.ToLower(name), position)
		return err
	}
	assert.Equal(t, "23514", pgCode(insert("", 5)), "a name has at least one character")
	assert.Equal(t, "23514", pgCode(insert(strings.Repeat("x", 41), 5)), "a name is at most 40 characters")
	assert.Equal(t, "23514", pgCode(insert("Other", -1)), "a position is not negative")
	assert.Equal(t, "23505", pgCode(insert("Other", 0)), "two rooms cannot share a place")
	assert.Equal(t, "23505", pgCode(insert("kitchen", 5)), "the name key is unique, even for a writer that skips the repository")
	require.NoError(t, insert("Other", 5))
}

// Rooms are added at the same moment: every room keeps its own place, none
// is lost, and no two share one. (Adds and removals together are in
// TestPlaceOrderHoldsUnderConcurrentChanges, in cmd/homeganizr.)
func TestRoomsAddedAtOnceKeepDistinctPlaces(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	home := d.home(t)
	const n = 24
	var wg sync.WaitGroup
	errs := make(chan error, n)
	for i := range n {
		wg.Go(func() {
			errs <- d.in(t, func(ctx context.Context) error {
				places := NewPlaceRepository()
				if err := places.Lock(ctx); err != nil {
					return err
				}
				_, err := places.Create(ctx, newPlace(home, fmt.Sprintf("Room %d", i)))
				return err
			})
		})
	}
	wg.Wait()
	close(errs)
	for err := range errs {
		require.NoError(t, err)
	}
	rows, err := d.owner.Query(t.Context(), `SELECT position FROM places WHERE parent_id = $1 AND deleted_at IS NULL ORDER BY position`, home)
	require.NoError(t, err)
	positions, err := pgx.CollectRows(rows, pgx.RowTo[int])
	require.NoError(t, err)
	want := make([]int, n)
	for i := range want {
		want[i] = i
	}
	assert.Equal(t, want, positions)
}

// A request that cannot have the places lock within the wait gives up with
// ErrPlacesBusy, instead of holding its connection until the statement
// timeout.
func TestThePlacesLockWaitIsBounded(t *testing.T) {
	d := newTestDB(t)
	release := heldTx(t, NewTransactor(d.app).Do, NewPlaceRepository().Lock)
	waiter := &PlaceRepository{lockWait: 150 * time.Millisecond}
	start := time.Now()
	assert.ErrorIs(t, d.in(t, waiter.Lock), store.ErrPlacesBusy)
	assert.Less(t, time.Since(start), 5*time.Second, "it did not wait for the holder")
	require.NoError(t, release())
	require.NoError(t, d.in(t, waiter.Lock), "once the holder is gone the lock is had at once")
}

// The wait is bounded for the lock call only: afterwards the transaction is
// back at the timeout it had, and so is the connection once it ends. The pool
// has one connection, so each check below runs on the connection the
// transaction used.
func TestThePlacesLockWaitDoesNotOutliveTheLock(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	cfg, err := pgxpool.ParseConfig(d.appURL)
	require.NoError(t, err)
	cfg.MaxConns = 1
	cfg.ConnConfig.RuntimeParams["lock_timeout"] = "7s" // the connection's own value, to be put back
	pool, err := pgxpool.NewWithConfig(t.Context(), cfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	repo := &PlaceRepository{lockWait: 150 * time.Millisecond}

	require.NoError(t, NewTransactor(pool).Do(t.Context(), func(ctx context.Context) error {
		require.NoError(t, repo.Lock(ctx))
		var wait string
		require.NoError(t, txOf(ctx).QueryRow(ctx, `SHOW lock_timeout`).Scan(&wait))
		assert.Equal(t, "7s", wait, "later waits in the transaction are not cut short")
		return nil
	}))
	var wait string
	require.NoError(t, pool.QueryRow(t.Context(), `SHOW lock_timeout`).Scan(&wait))
	assert.Equal(t, "7s", wait, "nothing leaks to the connection's next use")
}

// tryPlaces runs fn in a transaction and answers its error.
func (d testDB) tryPlaces(t *testing.T, fn func(ctx context.Context, places *PlaceRepository) error) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error { return fn(ctx, NewPlaceRepository()) })
}

// The database holds the shape of the tree itself: these changes skip every
// check of the service.
func TestTheDatabaseHoldsTheTree(t *testing.T) {
	d := newTestDB(t)
	actor := d.household(t, "a@example.com")
	home := d.home(t)
	garage := d.addRoom(t, "Garage")
	shelf := d.addPlace(t, garage.ID, "Shelf")
	box := d.addPlace(t, shelf.ID, "Box")
	gone := d.addRoom(t, "Gone")
	require.NoError(t, d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error { return p.Delete(ctx, gone.ID, actor, at) }))
	move := func(id, parent uuid.UUID) error {
		return d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error {
			_, err := p.Move(ctx, id, parent, at)
			return err
		})
	}
	add := func(parent uuid.UUID) error {
		return d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error {
			_, err := p.Create(ctx, newPlace(parent, "New"))
			return err
		})
	}

	assert.ErrorIs(t, move(garage.ID, box.ID), store.ErrPlaceInsideItself)
	assert.ErrorIs(t, move(garage.ID, garage.ID), store.ErrPlaceInsideItself)
	assert.ErrorIs(t, move(home, garage.ID), store.ErrHomeIsFixed)
	for name, parent := range map[string]uuid.UUID{"unknown": newID(), "deleted": gone.ID} {
		assert.ErrorIs(t, move(shelf.ID, parent), store.ErrPlaceParentNotFound, name)
		assert.ErrorIs(t, add(parent), store.ErrPlaceParentNotFound, name)
	}
	assert.ErrorIs(t, d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error { return p.Delete(ctx, home, actor, at) }), store.ErrNotFound)
	err := d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error {
		_, err := p.CreateHome(ctx, newID(), "Home", "home", at)
		return err
	})
	assert.Equal(t, "23505", pgCode(err), "one Home")
	// Not even the owner role's writes break these.
	_, err = d.owner.Exec(t.Context(), `UPDATE places SET parent_id = NULL WHERE id = $1`, garage.ID)
	assert.Equal(t, "23514", pgCode(err), "no place becomes Home")
	_, err = d.owner.Exec(t.Context(), `UPDATE places SET deleted_at = now(), deleted_by = $2 WHERE id = $1`, home, actor)
	assert.Equal(t, "23514", pgCode(err), "Home is not deleted")

	// Home is no place for a task: a task there has none.
	tasks := NewTaskRepository()
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate, PlaceID: &box.ID})
	atHome := store.TaskFields{Title: "t", Schedule: noDate, PlaceID: &home}
	err = d.in(t, func(ctx context.Context) error { _, err := tasks.Create(ctx, newID(), atHome, at); return err })
	assert.ErrorIs(t, err, store.ErrTaskPlaceNotFound)
	err = d.in(t, func(ctx context.Context) error { _, err := tasks.Update(ctx, task.ID, atHome, at); return err })
	assert.ErrorIs(t, err, store.ErrTaskPlaceNotFound)

	require.NoError(t, move(shelf.ID, home))
	assert.Equal(t, []string{"Garage", "Shelf"}, d.roomNames(t), "it goes last")
	assert.Equal(t, []string{"Box"}, d.names(t, shelf.ID), "with what is inside it")
}

func TestTheDatabaseHoldsTheDepth(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	parent := d.home(t)
	path := []uuid.UUID{parent}
	for i := 2; i <= store.MaxPlaceDepth; i++ {
		parent = d.addPlace(t, parent, fmt.Sprintf("Level %d", i)).ID
		path = append(path, parent)
	}
	err := d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error {
		_, err := p.Create(ctx, newPlace(parent, "Level 11"))
		return err
	})
	assert.ErrorIs(t, err, store.ErrPlaceTooDeep)

	// A place that holds another one takes two levels.
	top := d.addRoom(t, "Top")
	d.addPlace(t, top.ID, "Under")
	move := func(to uuid.UUID) error {
		return d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error {
			_, err := p.Move(ctx, top.ID, to, at)
			return err
		})
	}
	assert.ErrorIs(t, move(path[8]), store.ErrPlaceTooDeep, "levels 10 and 11")
	assert.NoError(t, move(path[7]), "levels 9 and 10")
}

// Two moves that are each fine alone and together make a loop, or a path too
// long, started at once without the service's lock: the trigger takes it, so
// the second waits for the first, and then sees it.
func TestOppositeMovesAtOnceMakeNoLoop(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	x, y := d.addRoom(t, "X"), d.addRoom(t, "Y")
	inX, inY := d.addPlace(t, x.ID, "In X"), d.addPlace(t, y.ID, "In Y") // so that no row lock helps
	first := make(chan struct{})
	release := make(chan struct{})
	letGo := sync.OnceFunc(func() { close(release) })
	defer letGo()
	done := make(chan error, 2)
	go func() {
		done <- d.in(t, func(ctx context.Context) error {
			_, err := NewPlaceRepository().Move(ctx, x.ID, inY.ID, at)
			close(first)
			<-release
			return err
		})
	}()
	<-first
	second := make(chan error, 1)
	go func() {
		second <- d.in(t, func(ctx context.Context) error {
			_, err := NewPlaceRepository().Move(ctx, y.ID, inX.ID, at)
			return err
		})
	}()
	require.Eventually(t, func() bool { return lockWaiters(t, d) > 0 }, 4*time.Second, 10*time.Millisecond, "the second move waits for the first")
	letGo()
	require.NoError(t, <-done)
	assert.ErrorIs(t, <-second, store.ErrPlaceInsideItself)
}

func TestDeletingAPlaceMovesWhatItHeldUp(t *testing.T) {
	d := newTestDB(t)
	actor := d.household(t, "a@example.com")
	garage := d.addRoom(t, "Garage")
	first := d.addPlace(t, garage.ID, "First")
	shelf := d.addPlace(t, garage.ID, "Shelf")
	d.addPlace(t, garage.ID, "Last")
	box := d.addPlace(t, shelf.ID, "Box")
	d.addPlace(t, shelf.ID, "Shelf") // its parent's name, which is freed
	onShelf, _ := d.addTask(t, store.TaskFields{Title: "s", Schedule: noDate, PlaceID: &shelf.ID})
	inBox, _ := d.addTask(t, store.TaskFields{Title: "b", Schedule: noDate, PlaceID: &box.ID})
	placeOf := func(id uuid.UUID) *uuid.UUID {
		var place *uuid.UUID
		require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT place_id FROM tasks WHERE id = $1`, id).Scan(&place))
		return place
	}
	remove := func(id uuid.UUID) error {
		return d.tryPlaces(t, func(ctx context.Context, p *PlaceRepository) error { return p.Delete(ctx, id, actor, at) })
	}

	require.NoError(t, remove(shelf.ID))
	assert.Equal(t, []string{"First", "Box", "Shelf", "Last"}, d.names(t, garage.ID), "in its spot, in their order")
	assert.Equal(t, &garage.ID, placeOf(onShelf.ID), "its tasks go to its parent")
	assert.Equal(t, &box.ID, placeOf(inBox.ID), "a deeper place keeps its own")
	assert.ErrorIs(t, remove(shelf.ID), store.ErrNotFound)

	// A name that is already there refuses the whole deletion.
	d.addPlace(t, first.ID, "BOX")
	assert.ErrorIs(t, remove(first.ID), store.ErrPlaceNameTaken)
	assert.Equal(t, []string{"First", "Box", "Shelf", "Last"}, d.names(t, garage.ID))

	require.NoError(t, remove(garage.ID))
	assert.Equal(t, []string{"First", "Box", "Shelf", "Last"}, d.roomNames(t))
	assert.Nil(t, placeOf(onShelf.ID), "the tasks of a room lose their place")
	assert.Equal(t, &box.ID, placeOf(inBox.ID))
}

// A task lists with the room its place is in, however deep the place.
func TestATaskShowsTheRoomItsPlaceIsIn(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	garage := d.addRoom(t, "Garage")
	shelf := d.addPlace(t, garage.ID, "Shelf")
	box := d.addPlace(t, shelf.ID, "Box")
	task, occ := d.addTask(t, store.TaskFields{Title: "b", Schedule: noDate, PlaceID: &box.ID})
	home := d.home(t)
	want := store.Room{ID: garage.ID, Name: "Garage"}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := NewOccurrenceRepository().ListOpen(ctx)
		require.NoError(t, err)
		require.Len(t, list, 1)
		assert.Equal(t, occ.ID, list[0].ID)
		require.NotNil(t, list[0].Room)
		assert.Equal(t, want, *list[0].Room)
		assert.Equal(t, &store.TaskPlace{ID: box.ID, Name: "Box"}, list[0].Place)
		got, err := NewTaskRepository().Get(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, &box.ID, got.PlaceID)
		assert.Equal(t, &garage.ID, got.RoomID)
		for _, id := range []uuid.UUID{garage.ID, shelf.ID, box.ID} {
			room, err := NewPlaceRepository().RoomOf(ctx, id)
			require.NoError(t, err)
			assert.Equal(t, garage.ID, room)
		}
		_, err = NewPlaceRepository().RoomOf(ctx, home)
		assert.ErrorIs(t, err, store.ErrNotFound, "Home is no room")
		return nil
	}))
}

// fillPlace adds n places to parent, past the repository, and moves each one
// position on, so that the table holds old rows too. No statistics are
// gathered: PostgreSQL plans for the table as it was when small.
func (d testDB) fillPlace(t *testing.T, parent uuid.UUID, n int) {
	t.Helper()
	_, err := d.owner.Exec(t.Context(), `INSERT INTO places (id, parent_id, name, name_key, position, created_at, updated_at)
		SELECT gen_random_uuid(), $1, 'P' || n, 'p' || n, n, now(), now() FROM generate_series(1, $2::int) AS n`, parent, n)
	require.NoError(t, err)
	_, err = d.owner.Exec(t.Context(), `UPDATE places SET position = position + 1 WHERE parent_id = $1`, parent)
	require.NoError(t, err)
}

// blocksRead is how many 8 kB blocks the statement reads, by its plan, with
// what its functions and triggers read.
func blocksRead(ctx context.Context, t *testing.T, tx pgx.Tx, statement string) int {
	t.Helper()
	var raw []byte
	require.NoError(t, tx.QueryRow(ctx, `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) `+statement, pgx.QueryExecModeSimpleProtocol).Scan(&raw))
	var plans []struct {
		Plan struct {
			Hit  int `json:"Shared Hit Blocks"`
			Read int `json:"Shared Read Blocks"`
		}
	}
	require.NoError(t, json.Unmarshal(raw, &plans))
	require.Len(t, plans, 1)
	return plans[0].Plan.Hit + plans[0].Plan.Read
}

// blocksOfTransaction is how many 8 kB blocks of the tables and their indexes
// the transaction has read so far.
func blocksOfTransaction(ctx context.Context, t *testing.T, tx pgx.Tx) int {
	t.Helper()
	return count(t, ctx, tx, `SELECT coalesce(sum(pg_stat_get_xact_blocks_fetched(oid)), 0)::int
		FROM pg_class WHERE relnamespace = 'public'::regnamespace`)
}

// Finding a place's room looks up the places above it, one by one, however
// many places there are, with the generic plan too: the one PostgreSQL uses
// once a connection has run the statement a few times. It runs with each
// read of a task.
func TestFindingARoomReadsOnlyThePath(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	place := d.addRoom(t, "Level 2")
	room := place.ID
	for i := 3; i <= store.MaxPlaceDepth; i++ {
		place = d.addPlace(t, place.ID, fmt.Sprintf("Level %d", i))
	}
	// The other places: the levels above filled, evenly.
	for id := place; id.ParentID != nil && *id.ParentID != d.home(t); {
		d.fillPlace(t, *id.ParentID, 237)
		require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT id, parent_id FROM places WHERE id = $1`, *id.ParentID).Scan(&id.ID, &id.ParentID))
	}
	for _, analyzed := range []bool{false, true} {
		if analyzed {
			_, err := d.owner.Exec(t.Context(), `VACUUM ANALYZE places`)
			require.NoError(t, err)
		}
		for _, mode := range []string{"force_custom_plan", "force_generic_plan"} {
			require.NoError(t, d.in(t, func(ctx context.Context) error {
				tx := txOf(ctx)
				_, err := tx.Exec(ctx, `SELECT set_config('plan_cache_mode', $1, true)`, mode)
				require.NoError(t, err)
				got, err := NewPlaceRepository().RoomOf(ctx, place.ID)
				require.NoError(t, err)
				assert.Equal(t, room, got)
				// The statement as the repository prepared it.
				var name string
				require.NoError(t, tx.QueryRow(ctx, `SELECT name FROM pg_prepared_statements WHERE statement LIKE '-- name: RoomOfPlace %'`).Scan(&name))
				blocks := blocksRead(ctx, t, tx, fmt.Sprintf(`EXECUTE %s ('%s')`, pgx.Identifier{name}.Sanitize(), place.ID))
				t.Logf("%s, analyzed %t: %d blocks", mode, analyzed, blocks)
				assert.Less(t, blocks, 150, "%s, analyzed %t", mode, analyzed)
				return nil
			}))
		}
	}
}

// analyze gives PostgreSQL statistics on the tables as they are now.
func (d testDB) analyze(t *testing.T) {
	t.Helper()
	_, err := d.owner.Exec(t.Context(), `ANALYZE`)
	require.NoError(t, err)
}

// Deleting a place that holds very many moves each of them up with a few
// lookups by id, not a reading of all the places for each, while
// others wait for the lock. So it is whatever PostgreSQL knows of the table
// (nothing yet, how it was when it was almost empty, how it is now), and with
// the generic plan too: the one it may use once a connection has run the
// statements a few times. Places inside one another are deleted in turn, so
// that the same places move again and again.
func TestDeletingAVeryLargePlaceReadsLittle(t *testing.T) {
	const children = 1900
	for _, statistics := range []string{"none", "old", "fresh"} {
		for _, mode := range []string{"auto", "force_generic_plan"} {
			t.Run(statistics+"/"+mode, func(t *testing.T) {
				d := newTestDB(t)
				actor := d.household(t, "a@example.com")
				if statistics == "old" {
					d.analyze(t)
				}
				nested := []store.Place{d.addRoom(t, "Level 2")}
				for i := 3; i < store.MaxPlaceDepth; i++ {
					nested = append(nested, d.addPlace(t, nested[len(nested)-1].ID, fmt.Sprintf("Level %d", i)))
				}
				d.fillPlace(t, nested[len(nested)-1].ID, children)
				if statistics == "fresh" {
					d.analyze(t)
				}
				require.NoError(t, d.in(t, func(ctx context.Context) error {
					tx := txOf(ctx)
					_, err := tx.Exec(ctx, `SELECT set_config('plan_cache_mode', $1, true)`, mode)
					require.NoError(t, err)
					for i := len(nested) - 1; i >= 0; i-- {
						start := time.Now()
						before := blocksOfTransaction(ctx, t, tx)
						require.NoError(t, NewPlaceRepository().Delete(ctx, nested[i].ID, actor, at))
						took := time.Since(start)
						blocks := blocksOfTransaction(ctx, t, tx) - before
						t.Logf("%s: %d blocks, %s", nested[i].Name, blocks, took)
						assert.Less(t, blocks, children*80, nested[i].Name)
						// Blocks do not show rows compared in memory, nor a
						// plan compiled for each place; the time does. The
						// limit is far above the usual tenth of a second.
						assert.Less(t, took, 1500*time.Millisecond, nested[i].Name)
					}
					return nil
				}))
				assert.Len(t, d.roomNames(t), children)
			})
		}
	}
}

// The places inside a deleted one take its spot in their order, with nothing
// in one position, also when places that left it made gaps between them.
func TestDeletingAPlaceWithGapsKeepsTheOrder(t *testing.T) {
	d := newTestDB(t)
	actor := d.household(t, "a@example.com")
	d.addRoom(t, "Before")
	box := d.addRoom(t, "Box")
	d.addRoom(t, "After")
	home := d.home(t)
	inside := map[string]store.Place{}
	for _, name := range []string{"P0", "P1", "P2", "P3", "P4"} {
		inside[name] = d.addPlace(t, box.ID, name)
	}
	require.NoError(t, d.tryPlaces(t, func(ctx context.Context, places *PlaceRepository) error {
		for _, name := range []string{"P0", "P2"} {
			if _, err := places.Move(ctx, inside[name].ID, home, at); err != nil {
				return err
			}
		}
		return places.Delete(ctx, box.ID, actor, at)
	}))
	assert.Equal(t, []string{"Before", "P1", "P3", "P4", "After", "P0", "P2"}, d.roomNames(t))
}
