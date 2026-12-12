package handler

import (
	"context"
	"errors"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Households is what the handler needs from the household service.
type Households interface {
	ChangeTimeZone(ctx context.Context, zone string) (store.Household, error)
}

// WithHouseholds gives the handler the household service. It returns h.
func (h *Handler) WithHouseholds(households Households) *Handler {
	h.households = households
	return h
}

func (h *Handler) UpdateHousehold(ctx context.Context, req gen.UpdateHouseholdRequestObject) (gen.UpdateHouseholdResponseObject, error) {
	var zone string
	if req.Body != nil {
		zone = req.Body.TimeZone
	}
	hh, err := h.households.ChangeTimeZone(ctx, zone)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.UpdateHousehold200JSONResponse(gen.Household{Id: hh.ID, TimeZone: hh.TimeZone}), nil
	case errors.Is(err, service.ErrNotOwner):
		return gen.UpdateHousehold403JSONResponse{NotHouseholdOwnerJSONResponse: notOwner(ctx)}, nil
	case errors.Is(err, service.ErrInvalidTimeZone):
		r, _ := signupRefusal(err)
		return gen.UpdateHousehold422JSONResponse(refuse(ctx, r)), nil
	case errors.As(err, &tooMany):
		return gen.UpdateHousehold429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}
