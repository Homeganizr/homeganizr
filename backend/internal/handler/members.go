package handler

import (
	"context"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Members is what the handler needs from the member service.
type Members interface {
	List(ctx context.Context) ([]service.ListedMember, error)
}

// WithMembers gives the handler the member service. It returns h.
func (h *Handler) WithMembers(members Members) *Handler {
	h.members = members
	return h
}

func (h *Handler) ListMembers(ctx context.Context, _ gen.ListMembersRequestObject) (gen.ListMembersResponseObject, error) {
	members, err := h.members.List(ctx)
	if err != nil {
		return nil, err
	}
	out := make(gen.Members, len(members))
	for i, m := range members {
		out[i] = gen.ListedMember{Id: m.ID, Name: m.Name, Colour: gen.MemberColour(m.Colour), Owner: m.Owner}
		if m.TwoStep {
			out[i].TwoStepSignIn = &m.TwoStep
		}
	}
	return gen.ListMembers200JSONResponse(out), nil
}

// memberToAPI is a member as the household sees them: no email, no settings.
func memberToAPI(m store.Member) gen.HouseholdMember {
	return gen.HouseholdMember{Id: m.ID, Name: m.Name, Colour: gen.MemberColour(m.Colour)}
}
