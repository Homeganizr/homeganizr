package mail

import (
	"context"
	"log/slog"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Dropped sends nothing: the emails of a demo server go nowhere. It logs that
// there was one, never to whom nor what it held.
type Dropped struct{}

func (Dropped) Send(ctx context.Context, _ Message) error {
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "email dropped: this server is a demo and sends none")
	return nil
}
