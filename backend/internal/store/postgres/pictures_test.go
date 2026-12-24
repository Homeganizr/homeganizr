package postgres

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func keyNumber(n int) string { return fmt.Sprintf("%032x", n) }

func (d testDB) plan(t *testing.T, key string, due time.Time) {
	t.Helper()
	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewPictureErasureRepository().Plan(ctx, key, due) }))
}

func (d testDB) addPicture(t *testing.T, of store.PictureOf, key string) store.Picture {
	t.Helper()
	d.plan(t, key, at.Add(time.Hour))
	p := store.Picture{ID: newID(), Of: of, StorageKey: key, Width: 1600, Height: 900}
	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewPictureRepository().Create(ctx, p, at) }))
	return p
}

// due takes everything there is to erase at that moment.
func (d testDB) due(t *testing.T, when time.Time) []string {
	t.Helper()
	var keys []string
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		keys, err = NewPictureErasureRepository().Take(ctx, when, 1000)
		return err
	}))
	return keys
}

func TestPictureRepository(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	kitchen := d.addRoom(t, "Kitchen")
	drill, tent := d.addItem(t, kitchen.ID, "Drill"), d.addItem(t, kitchen.ID, "Tent")
	pictures := NewPictureRepository()
	ofPlace := d.addPicture(t, store.PictureOf{PlaceID: d.home(t)}, keyNumber(1))
	ofItem := d.addPicture(t, store.PictureOf{ItemID: drill.ID}, keyNumber(2))
	assert.Empty(t, d.due(t, at.Add(100*time.Hour)), "the pictures took their files off the list")

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		n, err := pictures.Count(ctx)
		require.NoError(t, err)
		assert.Equal(t, 2, n)
		got, err := pictures.Get(ctx, ofItem.ID)
		require.NoError(t, err)
		assert.Equal(t, ofItem, got)
		places, err := pictures.OfPlaces(ctx)
		require.NoError(t, err)
		assert.Equal(t, map[uuid.UUID]store.Picture{ofPlace.Of.PlaceID: ofPlace}, places)
		items, err := pictures.OfItems(ctx, []uuid.UUID{tent.ID, drill.ID})
		require.NoError(t, err)
		assert.Equal(t, map[uuid.UUID]store.Picture{drill.ID: ofItem}, items)
		_, err = pictures.Get(ctx, uuid.New())
		assert.ErrorIs(t, err, store.ErrNotFound)

		removed, err := pictures.Remove(ctx, store.PictureOf{ItemID: tent.ID})
		require.NoError(t, err)
		assert.False(t, removed)
		removed, err = pictures.Remove(ctx, ofItem.Of)
		require.NoError(t, err)
		assert.True(t, removed)
		removed, err = pictures.Remove(ctx, ofPlace.Of)
		require.NoError(t, err)
		assert.True(t, removed)
		return nil
	}))
	assert.ElementsMatch(t, []string{keyNumber(1), keyNumber(2)}, d.due(t, at))
}

// The database holds the rules of a picture whatever the code does.
func TestWhatMakesNoPicture(t *testing.T) {
	d := newTestDB(t)
	actor := d.household(t, "a@example.com")
	kitchen := d.addRoom(t, "Kitchen")
	gone := d.addRoom(t, "Gone")
	drill, lost := d.addItem(t, kitchen.ID, "Drill"), d.addItem(t, kitchen.ID, "Lost")
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		require.NoError(t, NewItemRepository().Delete(ctx, lost.ID, actor, at))
		return NewPlaceRepository().Delete(ctx, gone.ID, actor, at)
	}))
	d.addPicture(t, store.PictureOf{ItemID: drill.ID}, keyNumber(1))
	for n := 2; n <= 4; n++ {
		d.plan(t, keyNumber(n), at)
	}
	create := func(of store.PictureOf, key string) error {
		return d.in(t, func(ctx context.Context) error {
			return NewPictureRepository().Create(ctx, store.Picture{ID: newID(), Of: of, StorageKey: key, Width: 10, Height: 10}, at)
		})
	}
	for name, of := range map[string]store.PictureOf{
		"a deleted place":     {PlaceID: gone.ID},
		"a deleted item":      {ItemID: lost.ID},
		"nothing that exists": {ItemID: uuid.New()},
	} {
		assert.ErrorIs(t, create(of, keyNumber(2)), store.ErrPictureThingNotFound, name)
	}
	of := store.PictureOf{PlaceID: kitchen.ID}
	assert.ErrorIs(t, create(of, keyNumber(9)), store.ErrPictureFilesGone, "never planned")
	assert.Equal(t, codeUniqueViolation, pgCode(create(store.PictureOf{ItemID: drill.ID}, keyNumber(2))), "a second picture")
	assert.Equal(t, codeUniqueViolation, pgCode(create(of, keyNumber(1))), "another picture's files")
	assert.Equal(t, checkViolation, pgCode(create(store.PictureOf{PlaceID: kitchen.ID, ItemID: drill.ID}, keyNumber(2))), "of two things")
	for _, key := range []string{"", "../../etc/passwd", strings.Repeat("A", 32), strings.Repeat("a", 33)} {
		err := d.in(t, func(ctx context.Context) error { return NewPictureErasureRepository().Plan(ctx, key, at) })
		assert.Equal(t, checkViolation, pgCode(err), "%q is no name of the server's", key)
	}
	err := d.in(t, func(ctx context.Context) error { return NewPictureErasureRepository().Plan(ctx, keyNumber(1), at) })
	assert.ErrorIs(t, err, errPictureKeyInUse, "a picture's files are never planned to be erased")

	// Once they are being erased, files make no picture any more.
	require.ElementsMatch(t, []string{keyNumber(2), keyNumber(3), keyNumber(4)}, d.due(t, at))
	assert.ErrorIs(t, create(of, keyNumber(3)), store.ErrPictureFilesGone)
}

// Whatever removes the row of a picture writes its files down to be erased, in
// the same transaction.
func TestEveryWayAPictureGoesLeavesItsFilesToErase(t *testing.T) {
	d := newTestDB(t)
	actor := d.household(t, "a@example.com")
	room := d.addRoom(t, "Room")
	inner := d.addPlace(t, room.ID, "Shelf").ID
	one, two := d.addItem(t, room.ID, "One"), d.addItem(t, room.ID, "Two")
	d.addPicture(t, store.PictureOf{PlaceID: room.ID}, keyNumber(1))
	d.addPicture(t, store.PictureOf{PlaceID: inner}, keyNumber(2))
	d.addPicture(t, store.PictureOf{ItemID: one.ID}, keyNumber(3))
	d.addPicture(t, store.PictureOf{ItemID: two.ID}, keyNumber(4))
	d.addPicture(t, store.PictureOf{PlaceID: d.home(t)}, keyNumber(5))

	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewItemRepository().Delete(ctx, one.ID, actor, at) }))
	assert.Equal(t, []string{keyNumber(3)}, d.due(t, at))
	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewPlaceRepository().Delete(ctx, room.ID, actor, at) }))
	assert.Equal(t, []string{keyNumber(1)}, d.due(t, at), "what moved up keeps its picture")

	// A change that is rolled back erases nothing.
	failed := d.in(t, func(ctx context.Context) error {
		_, err := NewPictureRepository().Remove(ctx, store.PictureOf{ItemID: two.ID})
		require.NoError(t, err)
		return assert.AnError
	})
	require.ErrorIs(t, failed, assert.AnError)
	assert.Empty(t, d.due(t, at))

	d.exec(t, `DELETE FROM pictures`)
	assert.ElementsMatch(t, []string{keyNumber(2), keyNumber(4), keyNumber(5)}, d.due(t, at))
}

func TestFilesAreErasedUntilTheyAreGone(t *testing.T) {
	d := newTestDB(t)
	erasures := NewPictureErasureRepository()
	d.plan(t, keyNumber(1), at.Add(time.Hour))
	assert.Empty(t, d.due(t, at), "not before their time")

	// Finished or abandoned is only what is on the list and in the right state.
	require.NoError(t, d.in(t, func(ctx context.Context) error { return erasures.Erased(ctx, keyNumber(1)) }))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM picture_erasures`), "nobody erased it yet")
	require.NoError(t, d.in(t, func(ctx context.Context) error { return erasures.Abandon(ctx, keyNumber(1), at) }))

	when := at
	for _, wait := range []time.Duration{time.Minute, 2 * time.Minute, 4 * time.Minute} {
		require.Equal(t, []string{keyNumber(1)}, d.due(t, when))
		assert.Empty(t, d.due(t, when.Add(wait-time.Second)), "not again before %s", wait)
		when = when.Add(wait)
	}
	for range 8 {
		require.Equal(t, []string{keyNumber(1)}, d.due(t, when), "never given up")
		when = when.Add(5 * time.Hour)
	}
	require.NoError(t, d.in(t, func(ctx context.Context) error { return erasures.Erased(ctx, keyNumber(1)) }))
	assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM picture_erasures`))

	// Two at work at once take different files.
	for n := range 10 {
		d.plan(t, keyNumber(n), at)
	}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		first, err := erasures.Take(ctx, at, 4)
		require.NoError(t, err)
		require.Len(t, first, 4)
		second := d.due(t, at) //nolint:contextcheck // a transaction of its own while the first is still at it
		assert.Len(t, second, 6)
		assert.NotSubset(t, first, second)
		return nil
	}))
	_, err := erasures.Take(t.Context(), at, 1)
	assert.ErrorIs(t, err, ErrNoTransaction)
}

// The limit holds whatever the planner makes of the statement. With a table it
// believes to have one row, it looks the files to take up again for each row.
func TestNoMoreFilesAreTakenThanAskedFor(t *testing.T) {
	d := newTestDB(t)
	d.exec(t, `INSERT INTO picture_erasures (storage_key, due_at) SELECT lpad(to_hex(n), 32, '0'), '2026-01-01' FROM generate_series(1, 1000) n`)
	d.exec(t, `DELETE FROM picture_erasures WHERE storage_key <> lpad('1', 32, '0')`)
	d.exec(t, `ANALYZE picture_erasures`)
	d.exec(t, `INSERT INTO picture_erasures (storage_key, due_at) SELECT lpad(to_hex(n), 32, '0'), '2026-01-01' FROM generate_series(2, 301) n`)
	for range 3 {
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			keys, err := NewPictureErasureRepository().Take(ctx, at, 50)
			require.NoError(t, err)
			assert.Len(t, keys, 50)
			return nil
		}))
	}
	assert.Equal(t, 150, count(t, t.Context(), d.owner, `SELECT count(*) FROM picture_erasures WHERE erasing`))
}
