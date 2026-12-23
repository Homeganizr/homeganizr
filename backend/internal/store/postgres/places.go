package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// PlaceRepository stores the places of the transaction's household. It takes
// its queries from the household transaction in the context (Transactor.Do).
type PlaceRepository struct {
	// lockWait is how long Lock waits for the household's lock.
	lockWait time.Duration
}

// placesLockWait is how long a change to the household's places waits for
// its turn. The changes are short, so a wait this long means a pile-up, and
// the request gives up rather than hold a connection.
const placesLockWait = 2 * time.Second

func NewPlaceRepository() *PlaceRepository { return &PlaceRepository{lockWait: placesLockWait} }

func (r *PlaceRepository) Lock(ctx context.Context) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return boundedLock(ctx, q, r.lockWait, store.ErrPlacesBusy, func() error { return q.LockPlaces(ctx, household.String()) })
}

func (r *PlaceRepository) List(ctx context.Context) ([]store.Place, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListPlaces(ctx, household)
	if err != nil {
		return nil, err
	}
	places := make([]store.Place, len(rows))
	for i, row := range rows {
		places[i] = placeFromRow(row)
	}
	return places, nil
}

func (r *PlaceRepository) CreateHome(ctx context.Context, id uuid.UUID, name, nameKey string, at time.Time) (store.Place, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Place{}, err
	}
	row, err := q.CreateHome(ctx, gen.CreateHomeParams{ID: id, HouseholdID: household, Name: name, NameKey: nameKey, At: at})
	if err != nil {
		return store.Place{}, err
	}
	return placeFromRow(row), nil
}

func (r *PlaceRepository) Create(ctx context.Context, n store.NewPlace) (store.Place, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Place{}, err
	}
	row, err := q.CreatePlace(ctx, gen.CreatePlaceParams{
		ID: n.ID, HouseholdID: household, ParentID: n.ParentID, Name: n.Name, NameKey: n.NameKey, At: n.CreatedAt,
	})
	if err != nil {
		return store.Place{}, placeRule(err)
	}
	return placeFromRow(row), nil
}

func (r *PlaceRepository) Rename(ctx context.Context, id uuid.UUID, name, nameKey string, at time.Time) (store.Place, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Place{}, err
	}
	row, err := q.RenamePlace(ctx, gen.RenamePlaceParams{HouseholdID: household, ID: id, Name: name, NameKey: nameKey, UpdatedAt: at})
	if err != nil {
		return store.Place{}, notFound(placeRule(err))
	}
	return placeFromRow(row), nil
}

func (r *PlaceRepository) Move(ctx context.Context, id, parent uuid.UUID, at time.Time) (store.Place, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Place{}, err
	}
	row, err := q.MovePlace(ctx, gen.MovePlaceParams{ParentID: parent, At: at, HouseholdID: household, ID: id})
	if err != nil {
		return store.Place{}, notFound(placeRule(err))
	}
	return placeFromRow(row), nil
}

func (r *PlaceRepository) Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	removed, err := q.DeletePlace(ctx, gen.DeletePlaceParams{HouseholdID: household, ID: id, Actor: actor, At: at})
	if err != nil {
		return placeRule(err)
	}
	if !removed {
		return store.ErrNotFound
	}
	return nil
}

func (r *PlaceRepository) Reorder(ctx context.Context, parent uuid.UUID, ids []uuid.UUID, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return q.ReorderPlaces(ctx, gen.ReorderPlacesParams{At: at, Ids: ids, HouseholdID: household, ParentID: parent})
}

func (r *PlaceRepository) RoomOf(ctx context.Context, id uuid.UUID) (uuid.UUID, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return uuid.Nil, err
	}
	room, err := q.RoomOfPlace(ctx, gen.RoomOfPlaceParams{HouseholdID: household, ID: id})
	return room, notFound(err)
}

// placeRules maps the constraints of the places table, and the names its
// trigger raises under, to the rule each holds (00027_places.sql).
var placeRules = map[string]error{
	"places_parent_name_key": store.ErrPlaceNameTaken,
	"places_parent_fkey":     store.ErrPlaceParentNotFound,
	"places_max_depth":       store.ErrPlaceTooDeep,
	"places_no_cycle":        store.ErrPlaceInsideItself,
	"places_not_in_itself":   store.ErrPlaceInsideItself,
	"places_home_is_fixed":   store.ErrHomeIsFixed,
}

// placeRule maps the refusal of a change the tree does not allow.
func placeRule(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		if rule, ok := placeRules[pgErr.ConstraintName]; ok {
			return rule
		}
	}
	return err
}

func placeFromRow(row gen.Place) store.Place {
	return store.Place{
		ID: row.ID, HouseholdID: row.HouseholdID, ParentID: row.ParentID, Name: row.Name, NameKey: row.NameKey,
		CreatedAt: row.CreatedAt, UpdatedAt: row.UpdatedAt,
	}
}
