package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// RoomRepository stores the rooms of the transaction's household. It takes
// its queries from the household transaction in the context (Transactor.Do).
type RoomRepository struct {
	// lockWait is how long Lock waits for the household's lock.
	lockWait time.Duration
}

// roomsLockWait is how long a change to the household's set of rooms waits
// for its turn. The changes are single short statements, so a wait this long
// means a pile-up, and the request gives up rather than hold a connection.
const roomsLockWait = 2 * time.Second

func NewRoomRepository() *RoomRepository { return &RoomRepository{lockWait: roomsLockWait} }

// roomsNameKey is the unique index on a household's room name keys.
const roomsNameKey = "rooms_household_name_key"

func (r *RoomRepository) Lock(ctx context.Context) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	// Only the wait for the household's lock is bounded: the timeout is set
	// (local to the transaction) for the lock call and put back right after,
	// so a later wait (a row or index wait behind another request) is not cut
	// short, and a 55P03 there cannot surface as an unmapped 500.
	previous, err := q.GetLockTimeout(ctx)
	if err != nil {
		return err
	}
	if err := q.SetLockTimeout(ctx, fmt.Sprintf("%dms", r.lockWait.Milliseconds())); err != nil {
		return err
	}
	err = q.LockRooms(ctx, household.String())
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "55P03" { // lock_not_available
		return store.ErrRoomsBusy
	}
	if err != nil {
		return err
	}
	return q.SetLockTimeout(ctx, previous)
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
	row, err := q.CreateRoom(ctx, gen.CreateRoomParams{ID: n.ID, HouseholdID: household, Name: n.Name, NameKey: n.NameKey, At: n.CreatedAt})
	if uniqueViolation(err, roomsNameKey) {
		return store.Room{}, store.ErrRoomNameTaken
	}
	if err != nil {
		return store.Room{}, err
	}
	return roomFromRow(gen.ListRoomsRow(row)), nil
}

func (r *RoomRepository) Rename(ctx context.Context, id uuid.UUID, name, nameKey string, at time.Time) (store.Room, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Room{}, err
	}
	row, err := q.RenameRoom(ctx, gen.RenameRoomParams{HouseholdID: household, ID: id, Name: name, NameKey: nameKey, UpdatedAt: at})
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
