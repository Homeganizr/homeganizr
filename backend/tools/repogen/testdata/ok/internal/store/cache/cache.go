package cache

import (
	"context"

	"github.com/homeganizr/homeganizr/backend/tools/repogen/testdata/ok/internal/store"
)

type WidgetRepository struct{ next store.WidgetRepository }

type NoteRepository struct{ next store.NoteRepository }

func (c *NoteRepository) Read(ctx context.Context, id string) (string, error) {
	return c.next.Read(ctx, id)
}
