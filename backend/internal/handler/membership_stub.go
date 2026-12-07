package handler

import (
	"context"
	"errors"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// errMembershipNotBuilt is what every members and invites operation answers
// until it is served from the backend.
var errMembershipNotBuilt = errors.New("membership: not built yet")

func (h *Handler) ListInvites(context.Context, gen.ListInvitesRequestObject) (gen.ListInvitesResponseObject, error) {
	return nil, errMembershipNotBuilt
}

func (h *Handler) CreateInvite(context.Context, gen.CreateInviteRequestObject) (gen.CreateInviteResponseObject, error) {
	return nil, errMembershipNotBuilt
}

func (h *Handler) ResendInvite(context.Context, gen.ResendInviteRequestObject) (gen.ResendInviteResponseObject, error) {
	return nil, errMembershipNotBuilt
}

func (h *Handler) WithdrawInvite(context.Context, gen.WithdrawInviteRequestObject) (gen.WithdrawInviteResponseObject, error) {
	return nil, errMembershipNotBuilt
}

func (h *Handler) AcceptInvite(context.Context, gen.AcceptInviteRequestObject) (gen.AcceptInviteResponseObject, error) {
	return nil, errMembershipNotBuilt
}

func (h *Handler) RemoveMember(context.Context, gen.RemoveMemberRequestObject) (gen.RemoveMemberResponseObject, error) {
	return nil, errMembershipNotBuilt
}
