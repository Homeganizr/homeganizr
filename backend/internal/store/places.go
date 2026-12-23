package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
)

// What the database refuses about the tree of places. The service checks
// each rule first, under Lock; these are the second line of defence.
var (
	// ErrPlaceNameTaken: another place inside the same parent already has the
	// name, without regard to case.
	ErrPlaceNameTaken = errors.New("place name already in use inside this parent")
	// ErrPlaceParentNotFound: the parent is not a place of the household
	// (another household's looks the same).
	ErrPlaceParentNotFound = errors.New("no such parent place in the household")
	// ErrPlaceTooDeep: a path would be longer than MaxPlaceDepth.
	ErrPlaceTooDeep = errors.New("the path would be too long")
	// ErrPlaceInsideItself: the parent is the place itself, or inside it.
	ErrPlaceInsideItself = errors.New("a place cannot be inside itself")
	// ErrHomeIsFixed: Home is not moved, and no place becomes Home.
	ErrHomeIsFixed = errors.New("home is not moved or deleted")
)

// MaxPlaceDepth is the most places a path can have, Home included. The
// database holds it too (places_hold_the_tree in 00027_places.sql).
const MaxPlaceDepth = 10

// ErrPlacesBusy is returned by PlaceRepository.Lock when the household's
// lock on its places could not be had within the bounded wait: other
// requests of the household are changing them. Nothing was changed; trying
// again later is right.
var ErrPlacesBusy = errors.New("the household's places are busy")

// Place is a named spot in the home, that can hold other places. A place
// directly under Home is a room.
type Place struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	// ParentID is the place that holds it; nil for Home, and only for Home.
	ParentID *uuid.UUID
	Name     string
	// NameKey is what makes two names "the same" inside one parent.
	NameKey   string
	CreatedAt time.Time
	UpdatedAt time.Time
	// Picture is nil when it has none, and always as PlaceRepository returns
	// it: the service adds it.
	Picture *Picture
}

// Room is a place directly under Home, as a task shows it.
type Room struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	Name        string
}

// TaskPlace is the place a task is at, as a list shows it.
type TaskPlace struct {
	ID   uuid.UUID
	Name string
}

// NewPlace is a place to add to the transaction's household, after the
// others of its parent.
type NewPlace struct {
	ID       uuid.UUID
	ParentID uuid.UUID
	Name     string
	// NameKey: the service computes it from the name.
	NameKey   string
	CreatedAt time.Time
}

// PlaceRepository stores the places of the transaction's household.
type PlaceRepository interface {
	// Lock holds the household's lock on its places until the transaction
	// ends. Every change takes it before it reads the tree, so that what it
	// read is still true when it writes. It waits a few seconds at most, then
	// returns ErrPlacesBusy.
	Lock(ctx context.Context) error
	// List returns the current places, the places of one parent in the
	// household's order.
	List(ctx context.Context) ([]Place, error)
	// CreateHome adds the household's Home, the place with no parent. The
	// database refuses a second one.
	CreateHome(ctx context.Context, id uuid.UUID, name, nameKey string, at time.Time) (Place, error)
	// Create adds the place after the others of its parent. It returns
	// ErrPlaceNameTaken, ErrPlaceParentNotFound or ErrPlaceTooDeep.
	Create(ctx context.Context, p NewPlace) (Place, error)
	// Rename changes the place's name. It returns ErrNotFound for a place of
	// another household, and ErrPlaceNameTaken.
	Rename(ctx context.Context, id uuid.UUID, name, nameKey string, at time.Time) (Place, error)
	// Move puts the place, with everything inside it, after the places of
	// another parent. It returns ErrNotFound for a place of another
	// household, and ErrPlaceNameTaken, ErrPlaceParentNotFound,
	// ErrPlaceInsideItself, ErrPlaceTooDeep or ErrHomeIsFixed.
	Move(ctx context.Context, id, parent uuid.UUID, at time.Time) (Place, error)
	// Delete marks the place deleted and moves what it held up one level:
	// the places inside it take its spot, its items go to its parent, and its
	// tasks to its parent, or to no place when the parent is Home. The caller holds the household's
	// tasks lock too. It returns ErrNotFound for Home and for a place of
	// another household, and ErrPlaceNameTaken when a place that moves up
	// meets its name there.
	Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error
	// Reorder puts the places inside parent in that order. The list must hold
	// each of them once: the caller checks it, under Lock.
	Reorder(ctx context.Context, parent uuid.UUID, ids []uuid.UUID, at time.Time) error
	// RoomOf returns the room the place is in, itself when it is one. It
	// returns ErrNotFound for Home and for a place of another household.
	RoomOf(ctx context.Context, id uuid.UUID) (uuid.UUID, error)
}
