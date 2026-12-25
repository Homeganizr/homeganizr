package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// What the database refuses about an item.
var (
	// ErrItemPlaceNotFound: the place is not a current place.
	ErrItemPlaceNotFound = errors.New("no such place for the item")
	// ErrQuantityOutOfRange: a quantity would be below 0 or above MaxQuantity.
	ErrQuantityOutOfRange = errors.New("the quantity would be out of range")
)

// MaxQuantity is the highest quantity and minimum of an item; the database
// holds it too.
const MaxQuantity = 9999

// Item is a thing the household owns, kept in one place.
type Item struct {
	ID      uuid.UUID
	PlaceID uuid.UUID
	Name    string
	// NameKey is what a list is ordered by: the name without case and
	// accents, cut (the service makes it).
	NameKey string
	// Notes is empty when there are none, and always in a list of items.
	Notes string
	// Quantity is nil when the item is not counted.
	Quantity *int
	// Minimum is the quantity to keep at least; nil for none.
	Minimum *int
	// ExpiresOn is the zero Date when there is none.
	ExpiresOn schedule.Date
	// Picture is nil when it has none, and always as ItemRepository returns
	// it: the service adds it.
	Picture *Picture
}

// ItemName is what the search reads of an item.
type ItemName struct {
	ID      uuid.UUID
	PlaceID uuid.UUID
	Name    string
}

// ItemPosition is a place in the order of a list: just after the item with
// this name key and id. The zero value is before every item.
type ItemPosition struct {
	NameKey string
	ID      uuid.UUID
}

// ItemRepository stores the items. Every change is made under the lock on the
// places (PlaceRepository.Lock): the place of an item cannot be deleted, nor the
// items counted differently, before the transaction ends.
type ItemRepository interface {
	// Count returns how many current items there are.
	Count(ctx context.Context) (int, error)
	// ListIn returns at most limit of the items directly in the place, those
	// after the position, by name key and then id, without their notes.
	ListIn(ctx context.Context, place uuid.UUID, after ItemPosition, limit int) ([]Item, error)
	// Names returns the name and the place of every current item.
	Names(ctx context.Context) ([]ItemName, error)
	// ListExpiring returns at most limit of the items whose expiry date is
	// until or earlier, by date, then name key and id, without their notes and
	// name keys.
	ListExpiring(ctx context.Context, until schedule.Date, limit int) ([]Item, error)
	// ListLow returns at most limit of the items with a quantity below their
	// minimum, by name key and then id, without their notes and name keys.
	ListLow(ctx context.Context, limit int) ([]Item, error)
	// ListOfTask returns the items the task names, by name key and then id,
	// without their notes and name keys. None for a deleted task.
	ListOfTask(ctx context.Context, task uuid.UUID) ([]Item, error)
	// Get returns ErrNotFound for a deleted item; so does every method below.
	Get(ctx context.Context, id uuid.UUID) (Item, error)
	// Create adds the item, with the id it has. It returns
	// ErrItemPlaceNotFound.
	Create(ctx context.Context, item Item, at time.Time) (Item, error)
	// Update stores everything of the item but its place.
	Update(ctx context.Context, item Item, at time.Time) (Item, error)
	// Move changes the item's place. It returns ErrItemPlaceNotFound.
	Move(ctx context.Context, id, place uuid.UUID, at time.Time) (Item, error)
	// ChangeQuantity adds delta to the stored quantity, in one statement. An
	// item with no quantity keeps none. It returns ErrQuantityOutOfRange.
	ChangeQuantity(ctx context.Context, id uuid.UUID, delta int, at time.Time) (Item, error)
	// Delete marks the item deleted, and takes it off the tasks that name it.
	Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error
}
