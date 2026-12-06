package handler

import (
	"context"
	"errors"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// errLiveNotImplemented is what OpenLive answers until the live-updates
// backend step lands; the pipeline turns it into a 500 "internal" answer.
var errLiveNotImplemented = errors.New("live connection: not implemented yet")

// OpenLive is a placeholder: the next step of the live-updates slice
// replaces it with the WebSocket upgrade.
func (h *Handler) OpenLive(_ context.Context, _ gen.OpenLiveRequestObject) (gen.OpenLiveResponseObject, error) {
	return nil, errLiveNotImplemented
}
