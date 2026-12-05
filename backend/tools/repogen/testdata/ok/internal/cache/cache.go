package cache

import (
	"context"

	"github.com/homeganizr/homeganizr/backend/tools/repogen/testdata/ok/internal/repository"
)

type WidgetRepository struct{ next repository.WidgetRepository }

type NoteRepository struct{ next repository.NoteRepository }

func (c *NoteRepository) Read(ctx context.Context, id string) (string, error) {
	return c.next.Read(ctx, id)
}
