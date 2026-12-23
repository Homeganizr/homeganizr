package handler

import (
	"context"
	"errors"
	"net/http"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Places is what the handler needs from the place service.
type Places interface {
	List(ctx context.Context) ([]store.Place, error)
	Create(ctx context.Context, parent uuid.UUID, name string) (store.Place, error)
	Rename(ctx context.Context, id uuid.UUID, name string) (store.Place, error)
	Move(ctx context.Context, id, parent uuid.UUID) (store.Place, error)
	Delete(ctx context.Context, id uuid.UUID) error
	Reorder(ctx context.Context, parent uuid.UUID, order []uuid.UUID) ([]store.Place, error)
}

// WithPlaces gives the handler the place service. It returns h.
func (h *Handler) WithPlaces(places Places) *Handler {
	h.places = places
	return h
}

// Error codes of the place operations (see the contract). invalid_name is
// shared with the account operations.
const (
	codePlaceNameTaken    = "place_name_taken"
	codeMovedUpNameTaken  = "moved_up_name_taken"
	codePlaceTooDeep      = "place_too_deep"
	codePlaceInsideItself = "place_inside_itself"
	codeHomeIsFixed       = "home_is_fixed"
	codeTooManyPlaces     = "too_many_places"
	codePlacesChanged     = "places_changed"
	codePlaceNotFound     = "place_not_found"
	codeParentNotFound    = "parent_not_found"
)

// placeRefusals is the answer to each refusal of the place service.
var placeRefusals = []struct {
	err error
	refusal
}{
	{service.ErrPlaceNameBlank, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidPlaceNameBlank}},
	{service.ErrPlaceNameTooLong, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidPlaceNameTooLong}},
	{service.ErrPlaceNameUnusable, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidPlaceNameCharacters}},
	{service.ErrParentNotFound, refusal{status: http.StatusUnprocessableEntity, code: codeParentNotFound, field: "/parent_id", id: i18n.ErrorParentNotFound}},
	{service.ErrPlaceNotFound, refusal{status: http.StatusNotFound, code: codePlaceNotFound, id: i18n.ErrorPlaceNotFound}},
	{service.ErrPlaceNameTaken, refusal{status: http.StatusConflict, code: codePlaceNameTaken, id: i18n.ErrorPlaceNameTaken}},
	{service.ErrMovedUpNameTaken, refusal{status: http.StatusConflict, code: codeMovedUpNameTaken, id: i18n.ErrorMovedUpNameTaken}},
	{service.ErrPlaceTooDeep, refusal{status: http.StatusConflict, code: codePlaceTooDeep, field: "/parent_id", id: i18n.ErrorPlaceTooDeep}},
	{service.ErrPlaceInsideItself, refusal{status: http.StatusConflict, code: codePlaceInsideItself, field: "/parent_id", id: i18n.ErrorPlaceInsideItself}},
	{service.ErrHomeIsFixed, refusal{status: http.StatusConflict, code: codeHomeIsFixed, id: i18n.ErrorHomeIsFixed}},
	{service.ErrTooManyPlaces, refusal{status: http.StatusConflict, code: codeTooManyPlaces, id: i18n.ErrorTooManyPlaces}},
	{service.ErrPlacesChanged, refusal{status: http.StatusConflict, code: codePlacesChanged, field: "/place_ids", id: i18n.ErrorPlacesChanged}},
	{service.ErrPlacesBusy, refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorPlacesBusy}},
}

// refusePlace is the status and body of a refused change to a place; status
// 0 for an error that is not a refusal, which goes up to the pipeline.
// nameField is the field of the request a taken name is logged for.
func refusePlace(ctx context.Context, err error, nameField string) (int, gen.Error) {
	for _, r := range placeRefusals {
		if errors.Is(err, r.err) {
			if r.code == codePlaceNameTaken {
				r.field = nameField
			}
			return r.status, refuse(ctx, r.refusal)
		}
	}
	return 0, gen.Error{}
}

func (h *Handler) ListPlaces(ctx context.Context, _ gen.ListPlacesRequestObject) (gen.ListPlacesResponseObject, error) {
	places, err := h.places.List(ctx)
	if err != nil {
		return nil, err
	}
	return gen.ListPlaces200JSONResponse(placesToAPI(places)), nil
}

func (h *Handler) CreatePlace(ctx context.Context, req gen.CreatePlaceRequestObject) (gen.CreatePlaceResponseObject, error) {
	var body gen.CreatePlaceRequest
	if req.Body != nil {
		body = *req.Body
	}
	place, err := h.places.Create(ctx, body.ParentId, body.Name)
	if err == nil {
		return gen.CreatePlace201JSONResponse(placeToAPI(place)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.CreatePlace429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePlace(ctx, err, "/name"); status {
	case http.StatusConflict:
		return gen.CreatePlace409JSONResponse(refused), nil
	case http.StatusUnprocessableEntity:
		return gen.CreatePlace422JSONResponse(refused), nil
	case http.StatusServiceUnavailable:
		return gen.CreatePlace503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) RenamePlace(ctx context.Context, req gen.RenamePlaceRequestObject) (gen.RenamePlaceResponseObject, error) {
	var body gen.RenamePlaceRequest
	if req.Body != nil {
		body = *req.Body
	}
	place, err := h.places.Rename(ctx, req.PlaceId, body.Name)
	if err == nil {
		return gen.RenamePlace200JSONResponse(placeToAPI(place)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.RenamePlace429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePlace(ctx, err, "/name"); status {
	case http.StatusNotFound:
		return gen.RenamePlace404JSONResponse{PlaceNotFoundJSONResponse: gen.PlaceNotFoundJSONResponse(refused)}, nil
	case http.StatusConflict:
		return gen.RenamePlace409JSONResponse(refused), nil
	case http.StatusUnprocessableEntity:
		return gen.RenamePlace422JSONResponse{InvalidPlaceNameJSONResponse: gen.InvalidPlaceNameJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.RenamePlace503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) MovePlace(ctx context.Context, req gen.MovePlaceRequestObject) (gen.MovePlaceResponseObject, error) {
	var body gen.MovePlaceRequest
	if req.Body != nil {
		body = *req.Body
	}
	place, err := h.places.Move(ctx, req.PlaceId, body.ParentId)
	if err == nil {
		return gen.MovePlace200JSONResponse(placeToAPI(place)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.MovePlace429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePlace(ctx, err, "/parent_id"); status {
	case http.StatusNotFound:
		return gen.MovePlace404JSONResponse{PlaceNotFoundJSONResponse: gen.PlaceNotFoundJSONResponse(refused)}, nil
	case http.StatusConflict:
		return gen.MovePlace409JSONResponse(refused), nil
	case http.StatusUnprocessableEntity:
		return gen.MovePlace422JSONResponse{ParentNotFoundJSONResponse: gen.ParentNotFoundJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.MovePlace503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) ReorderPlaces(ctx context.Context, req gen.ReorderPlacesRequestObject) (gen.ReorderPlacesResponseObject, error) {
	var body gen.ReorderPlacesRequest
	if req.Body != nil {
		body = *req.Body
	}
	places, err := h.places.Reorder(ctx, req.PlaceId, body.PlaceIds)
	if err == nil {
		return gen.ReorderPlaces200JSONResponse(placesToAPI(places)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.ReorderPlaces429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePlace(ctx, err, "/name"); status {
	case http.StatusNotFound:
		return gen.ReorderPlaces404JSONResponse{PlaceNotFoundJSONResponse: gen.PlaceNotFoundJSONResponse(refused)}, nil
	case http.StatusConflict:
		return gen.ReorderPlaces409JSONResponse(refused), nil
	case http.StatusServiceUnavailable:
		return gen.ReorderPlaces503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) DeletePlace(ctx context.Context, req gen.DeletePlaceRequestObject) (gen.DeletePlaceResponseObject, error) {
	err := h.places.Delete(ctx, req.PlaceId)
	if err == nil {
		return gen.DeletePlace204Response{}, nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.DeletePlace429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePlace(ctx, err, "/name"); status {
	case http.StatusNotFound:
		return gen.DeletePlace404JSONResponse{PlaceNotFoundJSONResponse: gen.PlaceNotFoundJSONResponse(refused)}, nil
	case http.StatusConflict:
		return gen.DeletePlace409JSONResponse(refused), nil
	case http.StatusServiceUnavailable:
		return gen.DeletePlace503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

// tooManyPlaces is the answer to a member who changes places (or anything
// else with a limit per member) faster than the limit allows.
func tooManyPlaces(ctx context.Context, e *service.TooManyError) gen.TooManyRequestsJSONResponse {
	return gen.TooManyRequestsJSONResponse{
		Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyRequests, id: i18n.ErrorTooManyRequests}),
		Headers: gen.TooManyRequestsResponseHeaders{RetryAfter: retryAfter(e.RetryAfter)},
	}
}

func placeToAPI(p store.Place) gen.Place {
	return gen.Place{Id: p.ID, ParentId: p.ParentID, Name: p.Name, Picture: pictureToAPI(p.Picture)}
}

// placesToAPI is the list in its order; never nil, so that no places is []
// and not null.
func placesToAPI(places []store.Place) gen.Places {
	out := make(gen.Places, len(places))
	for i, p := range places {
		out[i] = placeToAPI(p)
	}
	return out
}

func roomToAPI(r store.Room) gen.Room { return gen.Room{Id: r.ID, Name: r.Name} }
