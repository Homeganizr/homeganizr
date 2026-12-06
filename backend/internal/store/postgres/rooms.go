package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// RoomRepository stores the rooms of the transaction's household. It takes
// its queries from the household transaction in the context (Transactor.Do).
type RoomRepository struct{}

func NewRoomRepository() *RoomRepository { return &RoomRepository{} }

// roomsNameKey is the unique index on a household's room names, ignoring case.
const roomsNameKey = "rooms_household_name_key"

func (r *RoomRepository) Lock(ctx context.Context) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return q.LockRooms(ctx, household.String())
}

func (r *RoomRepository) List(ctx context.Context) ([]store.Room, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListRooms(ctx, household)
	if err != nil {
		return nil, err
	}
	rooms := make([]store.Room, len(rows))
	for i, row := range rows {
		rooms[i] = roomFromRow(row)
	}
	return rooms, nil
}

func (r *RoomRepository) Create(ctx context.Context, n store.NewRoom) (store.Room, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Room{}, err
	}
	row, err := q.CreateRoom(ctx, gen.CreateRoomParams{ID: n.ID, HouseholdID: household, Name: n.Name, At: n.CreatedAt})
	if uniqueViolation(err, roomsNameKey) {
		return store.Room{}, store.ErrRoomNameTaken
	}
	if err != nil {
		return store.Room{}, err
	}
	return roomFromRow(gen.ListRoomsRow(row)), nil
}

func (r *RoomRepository) Rename(ctx context.Context, id uuid.UUID, name string, at time.Time) (store.Room, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Room{}, err
	}
	row, err := q.RenameRoom(ctx, gen.RenameRoomParams{HouseholdID: household, ID: id, Name: name, UpdatedAt: at})
	if uniqueViolation(err, roomsNameKey) {
		return store.Room{}, store.ErrRoomNameTaken
	}
	if err != nil {
		return store.Room{}, notFound(err)
	}
	return roomFromRow(gen.ListRoomsRow(row)), nil
}

func (r *RoomRepository) Delete(ctx context.Context, id uuid.UUID) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	n, err := q.DeleteRoom(ctx, gen.DeleteRoomParams{HouseholdID: household, ID: id})
	if err != nil {
		return err
	}
	if n == 0 {
		return store.ErrNotFound
	}
	return nil
}

func (r *RoomRepository) Reorder(ctx context.Context, ids []uuid.UUID, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return q.ReorderRooms(ctx, gen.ReorderRoomsParams{At: at, Ids: ids, HouseholdID: household})
}

func roomFromRow(row gen.ListRoomsRow) store.Room {
	return store.Room{ID: row.ID, HouseholdID: row.HouseholdID, Name: row.Name, CreatedAt: row.CreatedAt, UpdatedAt: row.UpdatedAt}
}
