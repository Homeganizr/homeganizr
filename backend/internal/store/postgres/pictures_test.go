package postgres

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func keyNumber(n int) string { return fmt.Sprintf("%032x", n) }

func (d tenancyDB) plan(t *testing.T, key string, due time.Time) {
	t.Helper()
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error { return NewPictureErasureRepository().Plan(ctx, key, due) }))
}

func (d tenancyDB) addPicture(t *testing.T, hh uuid.UUID, of store.PictureOf, key string) store.Picture {
	t.Helper()
	d.plan(t, key, at.Add(time.Hour))
	p := store.Picture{ID: newID(), Of: of, StorageKey: key, Width: 1600, Height: 900}
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return NewPictureRepository().Create(ctx, p, at) }))
	return p
}

// due takes everything there is to erase at that moment.
func (d tenancyDB) due(t *testing.T, when time.Time) []string {
	t.Helper()
	var keys []string
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		var err error
		keys, err = NewPictureErasureRepository().Take(ctx, when, 1000)
		return err
	}))
	return keys
}

func TestPictureRepository(t *testing.T) {
	d := newTenancyDB(t)
	hh, _ := d.household(t, "a@example.com")
	kitchen := d.addRoom(t, hh, "Kitchen")
	drill, tent := d.addItem(t, hh, kitchen.ID, "Drill"), d.addItem(t, hh, kitchen.ID, "Tent")
	pictures := NewPictureRepository()
	ofPlace := d.addPicture(t, hh, store.PictureOf{PlaceID: d.home(t, hh)}, keyNumber(1))
	ofItem := d.addPicture(t, hh, store.PictureOf{ItemID: drill.ID}, keyNumber(2))
	assert.Empty(t, d.due(t, at.Add(100*time.Hour)), "the pictures took their files off the list")

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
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
	d := newTenancyDB(t)
	a, actor := d.household(t, "a@example.com")
	b, _ := d.household(t, "b@example.com")
	kitchen := d.addRoom(t, a, "Kitchen")
	gone := d.addRoom(t, a, "Gone")
	drill, lost := d.addItem(t, a, kitchen.ID, "Drill"), d.addItem(t, a, kitchen.ID, "Lost")
	require.NoError(t, d.inHousehold(t, a, func(ctx context.Context) error {
		require.NoError(t, NewItemRepository().Delete(ctx, lost.ID, actor, at))
		return NewPlaceRepository().Delete(ctx, gone.ID, actor, at)
	}))
	d.addPicture(t, a, store.PictureOf{ItemID: drill.ID}, keyNumber(1))
	for n := 2; n <= 4; n++ {
		d.plan(t, keyNumber(n), at)
	}
	create := func(hh uuid.UUID, of store.PictureOf, key string) error {
		return d.inHousehold(t, hh, func(ctx context.Context) error {
			return NewPictureRepository().Create(ctx, store.Picture{ID: newID(), Of: of, StorageKey: key, Width: 10, Height: 10}, at)
		})
	}
	for name, tc := range map[string]struct {
		household uuid.UUID
		of        store.PictureOf
	}{
		"another household's place": {b, store.PictureOf{PlaceID: kitchen.ID}},
		"another household's item":  {b, store.PictureOf{ItemID: drill.ID}},
		"a deleted place":           {a, store.PictureOf{PlaceID: gone.ID}},
		"a deleted item":            {a, store.PictureOf{ItemID: lost.ID}},
		"nothing that exists":       {a, store.PictureOf{ItemID: uuid.New()}},
	} {
		assert.ErrorIs(t, create(tc.household, tc.of, keyNumber(2)), store.ErrPictureThingNotFound, name)
	}
	of := store.PictureOf{PlaceID: kitchen.ID}
	assert.ErrorIs(t, create(a, of, keyNumber(9)), store.ErrPictureFilesGone, "never planned")
	assert.Equal(t, codeUniqueViolation, pgCode(create(a, store.PictureOf{ItemID: drill.ID}, keyNumber(2))), "a second picture")
	assert.Equal(t, codeUniqueViolation, pgCode(create(a, of, keyNumber(1))), "another picture's files")
	assert.Equal(t, checkViolation, pgCode(create(a, store.PictureOf{PlaceID: kitchen.ID, ItemID: drill.ID}, keyNumber(2))), "of two things")
	for _, key := range []string{"", "../../etc/passwd", strings.Repeat("A", 32), strings.Repeat("a", 33)} {
		err := d.inIdentity(t, func(ctx context.Context) error { return NewPictureErasureRepository().Plan(ctx, key, at) })
		assert.Equal(t, checkViolation, pgCode(err), "%q is no name of the server's", key)
	}
	err := d.inIdentity(t, func(ctx context.Context) error { return NewPictureErasureRepository().Plan(ctx, keyNumber(1), at) })
	assert.Equal(t, codeUniqueViolation, pgCode(err), "a picture's files are never planned to be erased")

	// Once they are being erased, files make no picture any more.
	require.ElementsMatch(t, []string{keyNumber(2), keyNumber(3), keyNumber(4)}, d.due(t, at))
	assert.ErrorIs(t, create(a, of, keyNumber(3)), store.ErrPictureFilesGone)
}

func TestOneHouseholdCannotReachAnothersPictures(t *testing.T) {
	d := newTenancyDB(t)
	a, _ := d.household(t, "a@example.com")
	b, _ := d.household(t, "b@example.com")
	drill := d.addItem(t, a, d.home(t, a), "Drill")
	theirs := d.addPicture(t, a, store.PictureOf{ItemID: drill.ID}, keyNumber(1))
	home := d.addPicture(t, a, store.PictureOf{PlaceID: d.home(t, a)}, keyNumber(2))
	mine := d.addPicture(t, b, store.PictureOf{PlaceID: d.home(t, b)}, keyNumber(3))
	pictures := NewPictureRepository()

	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		n, err := pictures.Count(ctx)
		require.NoError(t, err)
		assert.Equal(t, 1, n)
		_, err = pictures.Get(ctx, theirs.ID)
		assert.ErrorIs(t, err, store.ErrNotFound)
		places, err := pictures.OfPlaces(ctx)
		require.NoError(t, err)
		assert.Equal(t, map[uuid.UUID]store.Picture{mine.Of.PlaceID: mine}, places)
		items, err := pictures.OfItems(ctx, []uuid.UUID{drill.ID})
		require.NoError(t, err)
		assert.Empty(t, items)
		for _, of := range []store.PictureOf{theirs.Of, home.Of} {
			removed, err := pictures.Remove(ctx, of)
			require.NoError(t, err)
			assert.False(t, removed)
		}
		return nil
	}))

	// The same with no household named in the statements: only the policies
	// stand between the two.
	d.asHousehold(t, b, func(ctx context.Context, tx pgx.Tx) {
		assert.Equal(t, 1, count(t, ctx, tx, `SELECT count(*) FROM pictures`))
		tag, err := tx.Exec(ctx, `DELETE FROM pictures`)
		require.NoError(t, err)
		assert.EqualValues(t, 1, tag.RowsAffected())
	})
	d.asApp(t, t.Context(), func(tx pgx.Tx) {
		assert.Zero(t, count(t, t.Context(), tx, `SELECT count(*) FROM pictures`), "no household, no picture")
	})
	d.plan(t, keyNumber(4), at.Add(time.Hour))
	for _, sql := range []string{
		`INSERT INTO pictures (id, household_id, item_id, storage_key, width, height, created_at)
			VALUES (gen_random_uuid(), '` + a.String() + `', '` + drill.ID.String() + `', '` + keyNumber(4) + `', 1, 1, now())`,
		`UPDATE pictures SET household_id = '` + a.String() + `'`,
		`UPDATE pictures SET storage_key = '` + keyNumber(1) + `'`,
		`SELECT count(*) FROM picture_erasures`,
		`DELETE FROM picture_erasures`,
		`UPDATE picture_erasures SET due_at = now()`,
		`INSERT INTO picture_erasures (storage_key, due_at) VALUES ('` + keyNumber(1) + `', now())`,
	} {
		d.asHousehold(t, b, func(ctx context.Context, tx pgx.Tx) {
			_, err := tx.Exec(ctx, sql)
			require.Error(t, err, sql)
			// The refusal of a policy, a missing right or, for the insert, of
			// the trigger, which does not see the other household's item.
			assert.Contains(t, []string{insufficientPrivilege, "23503"}, pgCode(err), sql)
		})
	}
}

// Whatever removes the row of a picture writes its files down to be erased, in
// the same transaction, and the list outlives the household.
func TestEveryWayAPictureGoesLeavesItsFilesToErase(t *testing.T) {
	d := newTenancyDB(t)
	hh, actor := d.household(t, "a@example.com")
	other, _ := d.household(t, "b@example.com")
	kept := d.addPicture(t, other, store.PictureOf{PlaceID: d.home(t, other)}, keyNumber(99))
	room := d.addRoom(t, hh, "Room")
	inner := d.addPlace(t, hh, room.ID, "Shelf").ID
	one, two := d.addItem(t, hh, room.ID, "One"), d.addItem(t, hh, room.ID, "Two")
	d.addPicture(t, hh, store.PictureOf{PlaceID: room.ID}, keyNumber(1))
	d.addPicture(t, hh, store.PictureOf{PlaceID: inner}, keyNumber(2))
	d.addPicture(t, hh, store.PictureOf{ItemID: one.ID}, keyNumber(3))
	d.addPicture(t, hh, store.PictureOf{ItemID: two.ID}, keyNumber(4))
	d.addPicture(t, hh, store.PictureOf{PlaceID: d.home(t, hh)}, keyNumber(5))

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return NewItemRepository().Delete(ctx, one.ID, actor, at) }))
	assert.Equal(t, []string{keyNumber(3)}, d.due(t, at))
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return NewPlaceRepository().Delete(ctx, room.ID, actor, at) }))
	assert.Equal(t, []string{keyNumber(1)}, d.due(t, at), "what moved up keeps its picture")

	// A change that is rolled back erases nothing.
	failed := d.inHousehold(t, hh, func(ctx context.Context) error {
		_, err := NewPictureRepository().Remove(ctx, store.PictureOf{ItemID: two.ID})
		require.NoError(t, err)
		return assert.AnError
	})
	require.ErrorIs(t, failed, assert.AnError)
	assert.Empty(t, d.due(t, at))

	_, err := d.superuser.Exec(t.Context(), `DELETE FROM households WHERE id = $1`, hh)
	require.NoError(t, err)
	assert.ElementsMatch(t, []string{keyNumber(2), keyNumber(4), keyNumber(5)}, d.due(t, at))
	assert.Equal(t, 1, count(t, t.Context(), d.superuser, `SELECT count(*) FROM pictures WHERE id = $1`, kept.ID))
}

func TestFilesAreErasedUntilTheyAreGone(t *testing.T) {
	d := newTenancyDB(t)
	erasures := NewPictureErasureRepository()
	d.plan(t, keyNumber(1), at.Add(time.Hour))
	assert.Empty(t, d.due(t, at), "not before their time")

	// Finished or abandoned is only what is on the list and in the right state.
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error { return erasures.Erased(ctx, keyNumber(1)) }))
	assert.Equal(t, 1, count(t, t.Context(), d.superuser, `SELECT count(*) FROM picture_erasures`), "nobody erased it yet")
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error { return erasures.Abandon(ctx, keyNumber(1), at) }))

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
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error { return erasures.Erased(ctx, keyNumber(1)) }))
	assert.Zero(t, count(t, t.Context(), d.superuser, `SELECT count(*) FROM picture_erasures`))

	// Two servers share the work.
	for n := range 10 {
		d.plan(t, keyNumber(n), at)
	}
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		first, err := erasures.Take(ctx, at, 4)
		require.NoError(t, err)
		require.Len(t, first, 4)
		second := d.due(t, at) //nolint:contextcheck // another server, in a transaction of its own while the first is still at it
		assert.Len(t, second, 6)
		assert.NotSubset(t, first, second)
		return nil
	}))
	_, err := erasures.Take(t.Context(), at, 1)
	assert.ErrorIs(t, err, ErrNoTransaction)
	err = d.inHousehold(t, uuid.New(), func(ctx context.Context) error { return erasures.Abandon(ctx, keyNumber(1), at) })
	assert.ErrorIs(t, err, ErrNotIdentityTransaction)
}

// The limit holds whatever the planner makes of the statement. With a table it
// believes to have one row, it looks the files to take up again for each row.
func TestNoMoreFilesAreTakenThanAskedFor(t *testing.T) {
	d := newTenancyDB(t)
	exec := func(sql string) {
		t.Helper()
		_, err := d.superuser.Exec(t.Context(), sql)
		require.NoError(t, err)
	}
	exec(`INSERT INTO picture_erasures (storage_key, due_at) SELECT lpad(to_hex(n), 32, '0'), '2026-01-01' FROM generate_series(1, 1000) n`)
	exec(`DELETE FROM picture_erasures WHERE storage_key <> lpad('1', 32, '0')`)
	exec(`ANALYZE picture_erasures`)
	exec(`INSERT INTO picture_erasures (storage_key, due_at) SELECT lpad(to_hex(n), 32, '0'), '2026-01-01' FROM generate_series(2, 301) n`)
	for range 3 {
		require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
			keys, err := NewPictureErasureRepository().Take(ctx, at, 50)
			require.NoError(t, err)
			assert.Len(t, keys, 50)
			return nil
		}))
	}
	assert.Equal(t, 150, count(t, t.Context(), d.superuser, `SELECT count(*) FROM picture_erasures WHERE erasing`))
}

// The functions run as the owner, whom row-level security binds too: each one
// works through the policies of the migration that name it. Without them the
// deletion of an item would leave its picture, and nothing would be erased.
func TestPictureFunctionsNeedTheirOwnerPolicies(t *testing.T) {
	for policy, broken := range map[string]func(t *testing.T, d tenancyDB, hh, actor uuid.UUID, item store.Item){
		"pictures_owner_": func(t *testing.T, d tenancyDB, hh, actor uuid.UUID, _ store.Item) {
			// Outside the household's setting, as for the owner's own hands.
			_, err := d.owner.Exec(t.Context(), `SELECT plan_picture($1, now())`, keyNumber(1))
			assert.NoError(t, err, "it does not see that the files belong to a picture")
		},
		"picture_erasures_owner": func(t *testing.T, d tenancyDB, hh, actor uuid.UUID, item store.Item) {
			err := d.inIdentity(t, func(ctx context.Context) error { return NewPictureErasureRepository().Plan(ctx, keyNumber(2), at) })
			assert.Equal(t, insufficientPrivilege, pgCode(err))
			err = d.inHousehold(t, hh, func(ctx context.Context) error { return NewItemRepository().Delete(ctx, item.ID, actor, at) })
			assert.Equal(t, insufficientPrivilege, pgCode(err), "an item whose picture cannot be erased is not deleted")
			assert.Empty(t, d.due(t, at.Add(time.Hour)))
		},
	} {
		t.Run(policy, func(t *testing.T) {
			d := newTenancyDB(t)
			hh, actor := d.household(t, "a@example.com")
			item := d.addItem(t, hh, d.home(t, hh), "Drill")
			d.addPicture(t, hh, store.PictureOf{ItemID: item.ID}, keyNumber(1))
			d.dropOwnerPolicies(t, func(p string) bool { return !strings.HasPrefix(p, policy) })
			broken(t, d, hh, actor, item)
		})
	}
}
