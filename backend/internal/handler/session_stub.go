package handler

import (
	"context"
	"errors"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// errNotBuilt is what the stubs below fail with. The pipeline's response error
// handler logs it and answers with the standard Error shape (500, code
// internal, a generic translated message), so nothing new reaches a person.
var errNotBuilt = errors.New("operation not built yet")

// STUBS. The operations below exist in the contract so that the screens can be
// built against the generated client. The step that builds the database, the
// services and the real handlers replaces every one of them, then deletes this
// file.

// CreateHousehold is a stub, to be replaced.
func (h *Handler) CreateHousehold(context.Context, gen.CreateHouseholdRequestObject) (gen.CreateHouseholdResponseObject, error) {
	return nil, errNotBuilt
}

// GetHouseholdCreation is a stub, to be replaced.
func (h *Handler) GetHouseholdCreation(context.Context, gen.GetHouseholdCreationRequestObject) (gen.GetHouseholdCreationResponseObject, error) {
	return nil, errNotBuilt
}

// SignIn is a stub, to be replaced.
func (h *Handler) SignIn(context.Context, gen.SignInRequestObject) (gen.SignInResponseObject, error) {
	return nil, errNotBuilt
}

// SignOut is a stub, to be replaced.
func (h *Handler) SignOut(context.Context, gen.SignOutRequestObject) (gen.SignOutResponseObject, error) {
	return nil, errNotBuilt
}

// GetMe is a stub, to be replaced.
func (h *Handler) GetMe(context.Context, gen.GetMeRequestObject) (gen.GetMeResponseObject, error) {
	return nil, errNotBuilt
}

// UpdateMe is a stub, to be replaced.
func (h *Handler) UpdateMe(context.Context, gen.UpdateMeRequestObject) (gen.UpdateMeResponseObject, error) {
	return nil, errNotBuilt
}
