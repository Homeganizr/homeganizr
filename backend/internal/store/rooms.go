package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
)

// ErrRoomNameTaken is returned when another room of the household already
// has the name, without regard to case.
var ErrRoomNameTaken = errors.New("room name already in use")

// ErrRoomsBusy is returned by RoomRepository.Lock when the household's lock
// on its rooms could not be had within the bounded wait: other requests of
// the household are changing the rooms. Nothing was changed; trying again
// later is right.
var ErrRoomsBusy = errors.New("the household's rooms are busy")

// Room is a room of a household. The household's rooms are read in their
// order.
type Room struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	Name        string
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

// NewRoom is a room to add to the transaction's household, after the others.
type NewRoom struct {
	ID uuid.UUID
	// Name is what members see.
	Name string
	// NameKey is what makes two names "the same": the repository refuses a
	// room whose key another room of the household has. The service computes
	// it from the name.
	NameKey   string
	CreatedAt time.Time
}

// RoomRepository stores the rooms of the transaction's household.
type RoomRepository interface {
	// Lock holds the household's lock on its set of rooms until the
	// transaction ends. A service takes it before reading the rooms in
	// order to add, remove or reorder them, so that what it read is still
	// true when it writes. It waits a few seconds at most, then returns
	// ErrRoomsBusy.
	Lock(ctx context.Context) error
	// List returns the rooms in the household's order.
	List(ctx context.Context) ([]Room, error)
	// Create adds the room after the others. It returns ErrRoomNameTaken
	// when another room has the same name key.
	Create(ctx context.Context, r NewRoom) (Room, error)
	// Rename changes the room's name. It returns ErrNotFound for a room of
	// another household, and ErrRoomNameTaken when another room has the same name key.
	Rename(ctx context.Context, id uuid.UUID, name, nameKey string, at time.Time) (Room, error)
	// Delete removes the room. It returns ErrNotFound for a room of another
	// household.
	Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error
	// Reorder puts the listed rooms in that order. The list must hold every
	// room of the household, once each: the caller checks it, under Lock.
	Reorder(ctx context.Context, ids []uuid.UUID, at time.Time) error
}
