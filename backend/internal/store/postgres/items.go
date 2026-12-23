package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// ItemRepository stores the items of the transaction's household. It takes
// its queries from the household transaction in the context (Transactor.Do).
type ItemRepository struct{}

func NewItemRepository() *ItemRepository { return &ItemRepository{} }

func (r *ItemRepository) Count(ctx context.Context) (int, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountItems(ctx, household)
	return int(n), err
}

func (r *ItemRepository) ListIn(ctx context.Context, place uuid.UUID, after store.ItemPosition, limit int) ([]store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListItemsInPlace(ctx, gen.ListItemsInPlaceParams{
		HouseholdID: household, PlaceID: place, AfterKey: after.NameKey, AfterID: after.ID, Page: int32(limit), //nolint:gosec // the service bounds it
	})
	if err != nil {
		return nil, err
	}
	items := make([]store.Item, len(rows))
	for i, row := range rows {
		expires, err := dateFromPG(row.ExpiresOn)
		if err != nil {
			return nil, err
		}
		items[i] = store.Item{
			ID: row.ID, PlaceID: row.PlaceID, Name: row.Name, NameKey: row.NameKey,
			Quantity: numberFromPG(row.Quantity), Minimum: numberFromPG(row.Minimum), ExpiresOn: expires,
		}
	}
	return items, nil
}

func (r *ItemRepository) ListExpiring(ctx context.Context, until schedule.Date, limit int) ([]store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListExpiringItems(ctx, gen.ListExpiringItemsParams{
		HouseholdID: household, Until: dateToPG(until), Page: int32(limit), //nolint:gosec // the service bounds it
	})
	if err != nil {
		return nil, err
	}
	items := make([]store.Item, len(rows))
	for i, row := range rows {
		if items[i], err = listedItem(row.ID, row.PlaceID, row.Name, row.Quantity, row.Minimum, row.ExpiresOn); err != nil {
			return nil, err
		}
	}
	return items, nil
}

func (r *ItemRepository) ListLow(ctx context.Context, limit int) ([]store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListLowItems(ctx, gen.ListLowItemsParams{HouseholdID: household, Page: int32(limit)}) //nolint:gosec // the service bounds it
	if err != nil {
		return nil, err
	}
	items := make([]store.Item, len(rows))
	for i, row := range rows {
		if items[i], err = listedItem(row.ID, row.PlaceID, row.Name, row.Quantity, row.Minimum, row.ExpiresOn); err != nil {
			return nil, err
		}
	}
	return items, nil
}

func (r *ItemRepository) Names(ctx context.Context) ([]store.ItemName, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListItemNames(ctx, household)
	if err != nil {
		return nil, err
	}
	names := make([]store.ItemName, len(rows))
	for i, row := range rows {
		names[i] = store.ItemName(row)
	}
	return names, nil
}

func (r *ItemRepository) Get(ctx context.Context, id uuid.UUID) (store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Item{}, err
	}
	return itemFromRow(q.GetItem(ctx, gen.GetItemParams{HouseholdID: household, ID: id}))
}

func (r *ItemRepository) Create(ctx context.Context, item store.Item, at time.Time) (store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Item{}, err
	}
	return itemFromRow(q.CreateItem(ctx, gen.CreateItemParams{
		ID: item.ID, HouseholdID: household, PlaceID: item.PlaceID, Name: item.Name, NameKey: item.NameKey, Notes: item.Notes,
		Quantity: numberToPG(item.Quantity), Minimum: numberToPG(item.Minimum), ExpiresOn: dateToPG(item.ExpiresOn), At: at,
	}))
}

func (r *ItemRepository) Update(ctx context.Context, item store.Item, at time.Time) (store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Item{}, err
	}
	return itemFromRow(q.UpdateItem(ctx, gen.UpdateItemParams{
		HouseholdID: household, ID: item.ID, Name: item.Name, NameKey: item.NameKey, Notes: item.Notes,
		Quantity: numberToPG(item.Quantity), Minimum: numberToPG(item.Minimum), ExpiresOn: dateToPG(item.ExpiresOn), UpdatedAt: at,
	}))
}

func (r *ItemRepository) Move(ctx context.Context, id, place uuid.UUID, at time.Time) (store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Item{}, err
	}
	return itemFromRow(q.MoveItem(ctx, gen.MoveItemParams{HouseholdID: household, ID: id, PlaceID: place, UpdatedAt: at}))
}

func (r *ItemRepository) ChangeQuantity(ctx context.Context, id uuid.UUID, delta int, at time.Time) (store.Item, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Item{}, err
	}
	if delta < -store.MaxQuantity || delta > store.MaxQuantity { // out of range from any quantity; and it fits the column's type below
		return store.Item{}, store.ErrQuantityOutOfRange
	}
	return itemFromRow(q.ChangeItemQuantity(ctx, gen.ChangeItemQuantityParams{HouseholdID: household, ID: id, Delta: int32(delta), UpdatedAt: at}))
}

func (r *ItemRepository) Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	removed, err := q.DeleteItem(ctx, gen.DeleteItemParams{HouseholdID: household, ID: id, Actor: actor, At: at})
	if err != nil {
		return err
	}
	if !removed {
		return store.ErrNotFound
	}
	return nil
}

// listedItem is an item of a list of the whole household's.
func listedItem(id, place uuid.UUID, name string, quantity, minimum *int32, expiresOn pgtype.Date) (store.Item, error) {
	expires, err := dateFromPG(expiresOn)
	return store.Item{
		ID: id, PlaceID: place, Name: name,
		Quantity: numberFromPG(quantity), Minimum: numberFromPG(minimum), ExpiresOn: expires,
	}, err
}

// itemFromRow is the item of a query's row, or the rule its refusal stands
// for (00028_items.sql).
func itemFromRow(row gen.Item, err error) (store.Item, error) {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.ConstraintName {
		case "items_place_fkey":
			return store.Item{}, store.ErrItemPlaceNotFound
		case "items_quantity_range":
			return store.Item{}, store.ErrQuantityOutOfRange
		}
	}
	if err != nil {
		return store.Item{}, notFound(err)
	}
	expires, err := dateFromPG(row.ExpiresOn)
	return store.Item{
		ID: row.ID, PlaceID: row.PlaceID, Name: row.Name, NameKey: row.NameKey, Notes: row.Notes,
		Quantity: numberFromPG(row.Quantity), Minimum: numberFromPG(row.Minimum), ExpiresOn: expires,
	}, err
}

func numberToPG(n *int) *int32 {
	if n == nil {
		return nil
	}
	v := int32(min(max(*n, -1), store.MaxQuantity+1)) // a value out of range stays out of range, and is refused by the column
	return &v
}

func numberFromPG(n *int32) *int {
	if n == nil {
		return nil
	}
	v := int(*n)
	return &v
}
