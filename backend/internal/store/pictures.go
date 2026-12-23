package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
)

var (
	// ErrPictureThingNotFound: a picture's place or item is not a current one
	// of the household (another household's looks the same).
	ErrPictureThingNotFound = errors.New("no such place or item for the picture in the household")
	// ErrPictureFilesGone: the files of a new picture are not planned, or are
	// being erased (see PictureErasureRepository.Plan).
	ErrPictureFilesGone = errors.New("the files of the picture are not planned any more")
)

// PictureOf is what a picture shows: a place or an item. The other id is
// uuid.Nil.
type PictureOf struct {
	PlaceID, ItemID uuid.UUID
}

// Picture is the one picture of a place or an item.
type Picture struct {
	ID uuid.UUID
	Of PictureOf
	// StorageKey names its files in the picture storage. It never leaves the
	// server.
	StorageKey string
	// Width and Height are the size of the large copy, in pixels.
	Width, Height int
}

// PictureRepository stores which pictures the transaction's household has, and
// not their files. Every change is made under the household's lock on its
// places (PlaceRepository.Lock). A picture that goes, by Remove or with its
// place, its item or its household, leaves its files to
// PictureErasureRepository.Take in the same transaction: the database does it.
type PictureRepository interface {
	// Count returns how many pictures the household has.
	Count(ctx context.Context) (int, error)
	// Get returns ErrNotFound for a picture of another household.
	Get(ctx context.Context, id uuid.UUID) (Picture, error)
	// OfPlaces returns the pictures of the household's places, by place.
	OfPlaces(ctx context.Context) (map[uuid.UUID]Picture, error)
	// OfItems returns the pictures of those items, by item.
	OfItems(ctx context.Context, items []uuid.UUID) (map[uuid.UUID]Picture, error)
	// Create gives a place or an item that has none its picture, whose files
	// were planned. It returns ErrPictureThingNotFound or ErrPictureFilesGone.
	Create(ctx context.Context, p Picture, at time.Time) error
	// Remove takes the picture of a place or an item away, and reports whether
	// there was one.
	Remove(ctx context.Context, of PictureOf) (bool, error)
}

// PictureErasureRepository is the list of picture files to erase. It belongs to
// no household, and outlives the one its files came from: it runs in an
// identity transaction, and holds nothing but names of files.
type PictureErasureRepository interface {
	// Plan writes down files that are about to be made, to be erased at due
	// unless a picture takes them before (PictureRepository.Create).
	Plan(ctx context.Context, key string, due time.Time) error
	// Abandon makes planned files due at that moment. It does nothing for files
	// a picture took.
	Abandon(ctx context.Context, key string, due time.Time) error
	// Take returns the keys of at most limit pictures whose files are due to be
	// erased at that moment. No picture can take them any more, and they are due
	// again later, further apart each time, until Erased.
	Take(ctx context.Context, at time.Time, limit int) ([]string, error)
	// Erased takes the files off the list: they are gone.
	Erased(ctx context.Context, key string) error
}
