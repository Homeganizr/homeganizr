// Package handler implements the generated strict server interface.
package handler

import (
	"context"
	"log/slog"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// HealthChecker is what the handler needs from the health service.
type HealthChecker interface {
	Check(ctx context.Context) (service.HealthStatus, error)
}

type Handler struct {
	health HealthChecker
}

var _ gen.StrictServerInterface = (*Handler)(nil)

func New(health HealthChecker) *Handler {
	return &Handler{health: health}
}

func (h *Handler) GetHealth(ctx context.Context, _ gen.GetHealthRequestObject) (gen.GetHealthResponseObject, error) {
	st, err := h.health.Check(ctx)
	if err != nil {
		// Handled here: the service and the repositories return the error
		// without logging it.
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "health check failed", observability.Err(err))
		return gen.GetHealth503JSONResponse{Code: "unavailable", Message: "a dependency is unavailable"}, nil
	}
	return gen.GetHealth200JSONResponse{Status: gen.Ok, Version: st.Version}, nil
}
