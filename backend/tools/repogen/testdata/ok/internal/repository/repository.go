package repository

import (
	"context"
	"net/url"
	"time"

	fixtime "github.com/homeganizr/homeganizr/backend/tools/repogen/testdata/ok/internal/tm"
)

type Item struct{ ID string }

type Option func(*Item)

// WidgetRepository exercises every signature shape.
type WidgetRepository interface {
	Get(ctx context.Context, id string) (Item, error)
	List(ctx context.Context, since time.Time, opts ...Option) ([]Item, int, error)
	Save(context.Context, Item) error
	Link(ctx context.Context, u *url.URL, at fixtime.Stamp) (*url.URL, error)
	Ping(ctx context.Context) error
	Shadow(ctx context.Context, repository string, time int, err error, start bool) error
}

// NoteRepository has a hand-written storage method and a hand-written cache.
type NoteRepository interface {
	Ping(ctx context.Context) error
	Read(ctx context.Context, id string) (string, error)
}

// notAnInterface is ignored: wrong name and unexported.
type notAnInterface interface{ X() }

// Helper does not end in Repository and is ignored.
type Helper interface{ X() }
