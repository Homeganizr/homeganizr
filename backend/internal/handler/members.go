package handler

import (
	"context"
	"errors"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// errMembersNotBuilt is what listing the members answers until it is served
// from the backend.
var errMembersNotBuilt = errors.New("members: not built yet")

func (h *Handler) ListMembers(context.Context, gen.ListMembersRequestObject) (gen.ListMembersResponseObject, error) {
	return nil, errMembersNotBuilt
}
