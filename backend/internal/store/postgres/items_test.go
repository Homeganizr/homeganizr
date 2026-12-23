package postgres

import (
	"context"
	"math/rand/v2"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func (d tenancyDB) addItem(t *testing.T, hh, place uuid.UUID, name string) store.Item {
	t.Helper()
	var item store.Item
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		var err error
		item, err = NewItemRepository().Create(ctx, store.Item{ID: newID(), PlaceID: place, Name: name}, at)
		return err
	}))
	return item
}

func number(n int) *int { return &n }

func TestItemRepository(t *testing.T) {
	d := newTenancyDB(t)
	hh, actor := d.household(t, "a@example.com")
	kitchen, hall := d.addRoom(t, hh, "Kitchen"), d.addRoom(t, hh, "Hall")
	items := NewItemRepository()

	flour := store.Item{
		ID: newID(), PlaceID: kitchen.ID, Name: "Flour", NameKey: "flour", Notes: "White\nsieved", Quantity: number(0), Minimum: number(2),
		ExpiresOn: schedule.Date{Year: 2027, Month: 3, Day: 2},
	}
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		created, err := items.Create(ctx, flour, at)
		require.NoError(t, err)
		assert.Equal(t, flour, created)
		got, err := items.Get(ctx, flour.ID)
		require.NoError(t, err)
		assert.Equal(t, flour, got)

		listed, err := items.ListIn(ctx, kitchen.ID, store.ItemPosition{}, 10)
		require.NoError(t, err)
		without := flour
		without.Notes = ""
		assert.Equal(t, []store.Item{without}, listed, "a list has no notes")
		names, err := items.Names(ctx)
		require.NoError(t, err)
		assert.Equal(t, []store.ItemName{{ID: flour.ID, PlaceID: kitchen.ID, Name: "Flour"}}, names)

		bare := store.Item{ID: flour.ID, PlaceID: kitchen.ID, Name: "Sugar"}
		got, err = items.Update(ctx, bare, at)
		require.NoError(t, err)
		assert.Equal(t, bare, got)
		got, err = items.ChangeQuantity(ctx, flour.ID, 3, at)
		require.NoError(t, err)
		assert.Nil(t, got.Quantity, "an item that is not counted stays so")

		got, err = items.Move(ctx, flour.ID, hall.ID, at)
		require.NoError(t, err)
		assert.Equal(t, hall.ID, got.PlaceID)
		n, err := items.Count(ctx)
		require.NoError(t, err)
		assert.Equal(t, 1, n)
		require.NoError(t, items.Delete(ctx, flour.ID, actor, at))
		n, err = items.Count(ctx)
		require.NoError(t, err)
		assert.Zero(t, n)
		_, err = items.Get(ctx, flour.ID)
		assert.ErrorIs(t, err, store.ErrNotFound)
		assert.ErrorIs(t, items.Delete(ctx, flour.ID, actor, at), store.ErrNotFound)
		return nil
	}))
	assert.Equal(t, 1, count(t, t.Context(), d.superuser, `SELECT count(*) FROM items WHERE deleted_at = $1 AND deleted_by = $2`, at, actor), "the row is kept, marked")

	_, err := items.Count(t.Context())
	assert.ErrorIs(t, err, ErrNoTransaction)
}

func TestOneHouseholdCannotReachAnothersItems(t *testing.T) {
	d := newTenancyDB(t)
	a, actorA := d.household(t, "a@example.com")
	b, actorB := d.household(t, "b@example.com")
	kitchen := d.addRoom(t, a, "Kitchen")
	drill := d.addItem(t, a, kitchen.ID, "Drill")
	mine := d.addItem(t, b, d.home(t, b), "Mine")
	items := NewItemRepository()

	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		names, err := items.Names(ctx)
		require.NoError(t, err)
		assert.Equal(t, []store.ItemName{{ID: mine.ID, PlaceID: mine.PlaceID, Name: "Mine"}}, names)
		listed, err := items.ListIn(ctx, kitchen.ID, store.ItemPosition{}, 10)
		require.NoError(t, err)
		assert.Empty(t, listed)
		_, err = items.Get(ctx, drill.ID)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = items.Update(ctx, drill, at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = items.ChangeQuantity(ctx, drill.ID, 1, at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = items.Move(ctx, drill.ID, mine.PlaceID, at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		assert.ErrorIs(t, items.Delete(ctx, drill.ID, actorB, at), store.ErrNotFound)
		return nil
	}))
	for name, write := range map[string]func(ctx context.Context) error{
		"create": func(ctx context.Context) error {
			_, err := items.Create(ctx, store.Item{ID: newID(), PlaceID: kitchen.ID, Name: "Sneaky"}, at)
			return err
		},
		"move": func(ctx context.Context) error {
			_, err := items.Move(ctx, mine.ID, kitchen.ID, at)
			return err
		},
	} {
		assert.ErrorIs(t, d.inHousehold(t, b, write), store.ErrItemPlaceNotFound, "%s into a's kitchen", name)
	}

	// The same without any household in the statements: only the policies
	// stand between the two households, and between the application and a
	// deleted item.
	d.asHousehold(t, b, func(ctx context.Context, tx pgx.Tx) {
		assert.Equal(t, 1, count(t, ctx, tx, `SELECT count(*) FROM items`))
		tag, err := tx.Exec(ctx, `UPDATE items SET name = 'Stolen'`)
		require.NoError(t, err)
		assert.EqualValues(t, 1, tag.RowsAffected())
		assert.Zero(t, count(t, ctx, tx, `SELECT count(*) FROM items WHERE id = $1`, drill.ID))
		// Nor through the function that deletes, named for either household.
		var removed bool
		require.NoError(t, tx.QueryRow(ctx, `SELECT remove_item($1, $2, $3, now())`, a, drill.ID, actorA).Scan(&removed))
		assert.False(t, removed)
		require.NoError(t, tx.QueryRow(ctx, `SELECT remove_item($1, $2, $3, now())`, b, drill.ID, actorB).Scan(&removed))
		assert.False(t, removed)
	})
	for _, sql := range []string{
		`INSERT INTO items (id, household_id, place_id, name, name_key, created_at, updated_at) SELECT gen_random_uuid(), '` + a.String() + `', '` + kitchen.ID.String() + `', 'Sneaky', 'sneaky', now(), now()`,
		`UPDATE items SET household_id = '` + a.String() + `'`,
		`UPDATE items SET deleted_at = now(), deleted_by = '` + actorB.String() + `'`,
		`DELETE FROM items`,
	} {
		d.asHousehold(t, b, func(ctx context.Context, tx pgx.Tx) {
			_, err := tx.Exec(ctx, sql)
			assert.Contains(t, []string{insufficientPrivilege, "23503"}, pgCode(err), sql)
		})
	}

	// No household named: nothing.
	assert.Zero(t, count(t, t.Context(), d.app, `SELECT count(*) FROM items`))
	assert.Equal(t, 1, count(t, t.Context(), d.superuser, `SELECT count(*) FROM items WHERE household_id = $1 AND name = 'Drill' AND deleted_at IS NULL`, a), "a's item is untouched")
	assert.Equal(t, 1, count(t, t.Context(), d.superuser, `SELECT count(*) FROM pg_class WHERE relname = 'items' AND relrowsecurity AND relforcerowsecurity`))
}

// asHousehold runs fn in a transaction of the application role that names
// the household, and rolls it back.
func (d tenancyDB) asHousehold(t *testing.T, hh uuid.UUID, fn func(ctx context.Context, tx pgx.Tx)) {
	t.Helper()
	d.asApp(t, t.Context(), func(tx pgx.Tx) {
		_, err := tx.Exec(t.Context(), setHousehold, hh.String())
		require.NoError(t, err)
		fn(t.Context(), tx)
	})
}

// incompressible is a text of n characters of four bytes each.
func incompressible(n int) string {
	rng := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // a test's text
	out := make([]rune, n)
	for i := range out {
		out[i] = rune(0x20000 + rng.IntN(0xA000))
	}
	return string(out)
}

// The pages of a place hold each current item once, by key and then id, and
// an item added, removed or renamed between two pages moves no other.
func TestItemPages(t *testing.T) {
	d := newTenancyDB(t)
	hh, actor := d.household(t, "a@example.com")
	kitchen, hall := d.addRoom(t, hh, "Kitchen"), d.addRoom(t, hh, "Hall")
	items := NewItemRepository()
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		add := func(place uuid.UUID, key string) store.Item {
			item, err := items.Create(ctx, store.Item{ID: newID(), PlaceID: place, Name: "x", NameKey: key}, at)
			require.NoError(t, err)
			return item
		}
		var want []uuid.UUID
		for _, key := range []string{"", "Z", "a", "a", "a", "a b", "ab", "é", "電"} {
			want = append(want, add(kitchen.ID, key).ID)
		}
		add(hall.ID, "a")
		require.NoError(t, items.Delete(ctx, add(kitchen.ID, "a").ID, actor, at))
		page := func(after store.ItemPosition, limit int) ([]uuid.UUID, store.ItemPosition) {
			listed, err := items.ListIn(ctx, kitchen.ID, after, limit)
			require.NoError(t, err)
			var ids []uuid.UUID
			for _, item := range listed {
				ids = append(ids, item.ID)
				after = store.ItemPosition{NameKey: item.NameKey, ID: item.ID}
			}
			return ids, after
		}
		for limit := 1; limit <= len(want)+1; limit++ {
			var got []uuid.UUID
			for ids, after := page(store.ItemPosition{}, limit); len(ids) > 0; ids, after = page(after, limit) {
				got = append(got, ids...)
			}
			assert.Equal(t, want, got, "pages of %d", limit)
		}

		_, after := page(store.ItemPosition{}, 4)
		require.NoError(t, items.Delete(ctx, want[3], actor, at)) // the item the page ended with
		add(kitchen.ID, "A")
		rest, _ := page(after, 100)
		assert.Equal(t, want[4:], rest)
		return nil
	}))
}

func TestItemTableRules(t *testing.T) {
	d := newTenancyDB(t)
	hh, actor := d.household(t, "a@example.com")
	kitchen := d.addRoom(t, hh, "Kitchen")
	items := NewItemRepository()
	create := func(item store.Item) error {
		return d.inHousehold(t, hh, func(ctx context.Context) error {
			item.ID = newID()
			if item.PlaceID == uuid.Nil {
				item.PlaceID = kitchen.ID
			}
			_, err := items.Create(ctx, item, at)
			return err
		})
	}
	assert.Equal(t, checkViolation, pgCode(create(store.Item{})), "a name has at least one character")
	assert.Equal(t, checkViolation, pgCode(create(store.Item{Name: strings.Repeat("x", 121)})))
	assert.Equal(t, checkViolation, pgCode(create(store.Item{Name: "x", Notes: strings.Repeat("x", 2001)})))
	assert.Equal(t, checkViolation, pgCode(create(store.Item{Name: "x", NameKey: strings.Repeat("x", 121)})))
	assert.NoError(t, create(store.Item{Name: "x", NameKey: incompressible(120)}), "the longest key fits in the index")
	assert.ErrorIs(t, create(store.Item{Name: "x", Quantity: number(-1)}), store.ErrQuantityOutOfRange)
	assert.ErrorIs(t, create(store.Item{Name: "x", Quantity: number(1 << 40)}), store.ErrQuantityOutOfRange)
	assert.Equal(t, checkViolation, pgCode(create(store.Item{Name: "x", Minimum: number(10000)})))
	assert.Equal(t, checkViolation, pgCode(create(store.Item{Name: "x", ExpiresOn: schedule.Date{Year: 1899, Month: 12, Day: 31}})))
	assert.ErrorIs(t, create(store.Item{Name: "x", PlaceID: newID()}), store.ErrItemPlaceNotFound)
	require.NoError(t, create(store.Item{Name: "x", PlaceID: d.home(t, hh)}), "Home is a place for an item")

	// A deleted place takes no item, whatever writes it.
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return NewPlaceRepository().Delete(ctx, kitchen.ID, actor, at) }))
	assert.ErrorIs(t, create(store.Item{Name: "x"}), store.ErrItemPlaceNotFound)
	_, err := d.superuser.Exec(t.Context(), `INSERT INTO items (id, household_id, place_id, name, name_key, created_at, updated_at) VALUES (gen_random_uuid(), $1, $2, 'x', 'x', now(), now())`, hh, kitchen.ID)
	assert.Equal(t, "23503", pgCode(err))
}

// The items of a deleted place go to the place that held it: Home for a room.
// What is elsewhere stays, and so does a deleted item: nothing shows it, and
// there is no limit to how many there are.
func TestDeletingAPlaceMovesItsItemsUp(t *testing.T) {
	d := newTenancyDB(t)
	hh, actor := d.household(t, "a@example.com")
	home := d.home(t, hh)
	garage := d.addRoom(t, hh, "Garage")
	shelf := d.addPlace(t, hh, garage.ID, "Shelf")
	box := d.addPlace(t, hh, shelf.ID, "Box")
	drill, old, bits := d.addItem(t, hh, shelf.ID, "Drill"), d.addItem(t, hh, shelf.ID, "Old drill"), d.addItem(t, hh, box.ID, "Bits")
	remove := func(place uuid.UUID) {
		t.Helper()
		require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return NewPlaceRepository().Delete(ctx, place, actor, at) }))
	}
	placeOf := func(id uuid.UUID) uuid.UUID {
		t.Helper()
		var place uuid.UUID
		require.NoError(t, d.superuser.QueryRow(t.Context(), `SELECT place_id FROM items WHERE id = $1`, id).Scan(&place))
		return place
	}
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return NewItemRepository().Delete(ctx, old.ID, actor, at) }))

	remove(shelf.ID)
	assert.Equal(t, garage.ID, placeOf(drill.ID))
	assert.Equal(t, shelf.ID, placeOf(old.ID), "a deleted item costs the deletion nothing")
	assert.Equal(t, box.ID, placeOf(bits.ID), "the box moved up with what is in it")
	remove(garage.ID)
	assert.Equal(t, home, placeOf(drill.ID))
}

// An item put in a place while the place is being deleted, by writers that
// skip the household's lock: the database alone keeps it out of a deleted
// place, whichever comes first.
func TestAnItemNeverEndsInAPlaceBeingDeleted(t *testing.T) {
	d := newTenancyDB(t)
	hh, actor := d.household(t, "a@example.com")
	home := d.home(t, hh)
	insert := func(ctx context.Context, place uuid.UUID) error {
		_, err := NewItemRepository().Create(ctx, store.Item{ID: newID(), PlaceID: place, Name: "Drill"}, at)
		return err
	}
	remove := func(ctx context.Context, place uuid.UUID) error {
		return NewPlaceRepository().Delete(ctx, place, actor, at)
	}
	race := func(place uuid.UUID, first, second func(context.Context, uuid.UUID) error) error {
		t.Helper()
		done := make(chan error, 1)
		require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
			if err := first(ctx, place); err != nil {
				return err
			}
			go func() { //nolint:contextcheck // another session, as another request's
				done <- d.inHousehold(t, hh, func(ctx context.Context) error { return second(ctx, place) })
			}()
			select {
			case err := <-done:
				t.Errorf("the second did not wait for the first: %v", err)
				done <- err
			case <-time.After(300 * time.Millisecond):
			}
			return nil
		}))
		return <-done
	}

	require.NoError(t, race(d.addRoom(t, hh, "Attic").ID, insert, remove))
	assert.Equal(t, 1, count(t, t.Context(), d.superuser, `SELECT count(*) FROM items WHERE place_id = $1`, home), "the item was there first: it moved up")
	assert.ErrorIs(t, race(d.addRoom(t, hh, "Cellar").ID, remove, insert), store.ErrItemPlaceNotFound)
	assert.Equal(t, 1, count(t, t.Context(), d.superuser, `SELECT count(*) FROM items`))
}

// Two changes of one quantity at once both count, in the statement alone:
// neither holds the household's lock here. A sum out of range changes
// nothing.
func TestQuantityChangesAtOnceBothCount(t *testing.T) {
	d := newTenancyDB(t)
	hh, _ := d.household(t, "a@example.com")
	items := NewItemRepository()
	item := d.addItem(t, hh, d.home(t, hh), "Eggs")
	item.Quantity = number(5)
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		_, err := items.Update(ctx, item, at)
		return err
	}))
	add := func(ctx context.Context, delta int) error {
		_, err := items.ChangeQuantity(ctx, item.ID, delta, at)
		return err
	}
	stored := func() int {
		return count(t, t.Context(), d.superuser, `SELECT quantity FROM items WHERE id = $1`, item.ID)
	}
	done := make(chan error, 1)
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		if err := add(ctx, 1); err != nil {
			return err
		}
		go func() { done <- d.inHousehold(t, hh, func(ctx context.Context) error { return add(ctx, 1) }) }() //nolint:contextcheck // another session, as another request's
		// The second is waiting for the row.
		time.Sleep(200 * time.Millisecond)
		return nil
	}))
	require.NoError(t, <-done)
	assert.Equal(t, 7, stored())

	for _, delta := range []int{-8, 9993, 1 << 40, -(1 << 40)} {
		assert.ErrorIs(t, d.inHousehold(t, hh, func(ctx context.Context) error { return add(ctx, delta) }), store.ErrQuantityOutOfRange)
	}
	assert.Equal(t, 7, stored())
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return add(ctx, 9992) }))
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error { return add(ctx, -9999) }))
	assert.Zero(t, stored())
}

// The lists of the whole household's items hold nothing of another
// household's and nothing deleted.
func TestTheItemListsHoldOnlyTheHouseholdsItems(t *testing.T) {
	d := newTenancyDB(t)
	a, actorA := d.household(t, "a@example.com")
	b, _ := d.household(t, "b@example.com")
	items := NewItemRepository()
	day := schedule.Date{Year: 2026, Month: 12, Day: 5}
	for _, hh := range []uuid.UUID{a, b} {
		home := d.home(t, hh)
		require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
			for _, name := range []string{"kept", "gone"} {
				item, err := items.Create(ctx, store.Item{ID: newID(), PlaceID: home, Name: name, NameKey: name, Quantity: number(0), Minimum: number(1), ExpiresOn: day}, at)
				require.NoError(t, err)
				if name == "gone" && hh == a {
					require.NoError(t, items.Delete(ctx, item.ID, actorA, at))
				}
			}
			return nil
		}))
	}
	require.NoError(t, d.inHousehold(t, a, func(ctx context.Context) error {
		expiring, err := items.ListExpiring(ctx, day, 10)
		require.NoError(t, err)
		low, err := items.ListLow(ctx, 10)
		require.NoError(t, err)
		for _, listed := range [][]store.Item{expiring, low} {
			require.Len(t, listed, 1)
			assert.Equal(t, "kept", listed[0].Name)
		}
		before, err := items.ListExpiring(ctx, day.AddDays(-1), 10)
		require.NoError(t, err)
		assert.Empty(t, before)
		return nil
	}))
	// Without the household in the statements, the policies alone.
	d.asHousehold(t, a, func(ctx context.Context, tx pgx.Tx) {
		assert.Equal(t, 1, count(t, ctx, tx, `SELECT count(*) FROM items WHERE expires_on <= '2026-12-12'`))
		assert.Equal(t, 1, count(t, ctx, tx, `SELECT count(*) FROM items WHERE quantity < minimum`))
	})
}
