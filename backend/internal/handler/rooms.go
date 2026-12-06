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

// Rooms is what the handler needs from the room service.
type Rooms interface {
	List(ctx context.Context) ([]store.Room, error)
	Create(ctx context.Context, name string) (store.Room, error)
	Rename(ctx context.Context, id uuid.UUID, name string) (store.Room, error)
	Delete(ctx context.Context, id uuid.UUID) error
	Reorder(ctx context.Context, order []uuid.UUID) ([]store.Room, error)
}

// WithRooms gives the handler the room service. It returns h.
func (h *Handler) WithRooms(rooms Rooms) *Handler {
	h.rooms = rooms
	return h
}

// Error codes of the room operations (see the contract). invalid_name is
// shared with the account operations.
const (
	codeRoomNameTaken = "room_name_taken"
	codeTooManyRooms  = "too_many_rooms"
	codeRoomsChanged  = "rooms_changed"
	codeRoomNotFound  = "room_not_found"
)

func (h *Handler) ListRooms(ctx context.Context, _ gen.ListRoomsRequestObject) (gen.ListRoomsResponseObject, error) {
	rooms, err := h.rooms.List(ctx)
	if err != nil {
		return nil, err
	}
	return gen.ListRooms200JSONResponse(roomsToAPI(rooms)), nil
}

func (h *Handler) CreateRoom(ctx context.Context, req gen.CreateRoomRequestObject) (gen.CreateRoomResponseObject, error) {
	var body gen.CreateRoomRequest
	if req.Body != nil {
		body = *req.Body
	}
	room, err := h.rooms.Create(ctx, body.Name)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.CreateRoom201JSONResponse(roomToAPI(room)), nil
	case errors.Is(err, service.ErrRoomNameBlank):
		return gen.CreateRoom422JSONResponse{InvalidRoomNameJSONResponse: gen.InvalidRoomNameJSONResponse(refuse(ctx, invalidRoomName(i18n.ErrorInvalidRoomNameBlank)))}, nil
	case errors.Is(err, service.ErrRoomNameTooLong):
		return gen.CreateRoom422JSONResponse{InvalidRoomNameJSONResponse: gen.InvalidRoomNameJSONResponse(refuse(ctx, invalidRoomName(i18n.ErrorInvalidRoomNameTooLong)))}, nil
	case errors.Is(err, service.ErrRoomNameUnusable):
		return gen.CreateRoom422JSONResponse{InvalidRoomNameJSONResponse: gen.InvalidRoomNameJSONResponse(refuse(ctx, invalidRoomName(i18n.ErrorInvalidRoomNameCharacters)))}, nil
	case errors.Is(err, service.ErrRoomNameTaken):
		return gen.CreateRoom409JSONResponse{RoomConflictJSONResponse: gen.RoomConflictJSONResponse(refuse(ctx, roomNameTaken()))}, nil
	case errors.Is(err, service.ErrTooManyRooms):
		return gen.CreateRoom409JSONResponse{RoomConflictJSONResponse: gen.RoomConflictJSONResponse(refuse(ctx, refusal{
			status: http.StatusConflict, code: codeTooManyRooms, id: i18n.ErrorTooManyRooms,
		}))}, nil
	case errors.Is(err, service.ErrRoomsBusy):
		return gen.CreateRoom503JSONResponse{RoomsBusyJSONResponse: gen.RoomsBusyJSONResponse(refuse(ctx, roomsBusy()))}, nil
	case errors.As(err, &tooMany):
		return gen.CreateRoom429JSONResponse{TooManyRequestsJSONResponse: tooManyRooms(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) RenameRoom(ctx context.Context, req gen.RenameRoomRequestObject) (gen.RenameRoomResponseObject, error) {
	var body gen.RenameRoomRequest
	if req.Body != nil {
		body = *req.Body
	}
	room, err := h.rooms.Rename(ctx, req.RoomId, body.Name)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.RenameRoom200JSONResponse(roomToAPI(room)), nil
	case errors.Is(err, service.ErrRoomNameBlank):
		return gen.RenameRoom422JSONResponse{InvalidRoomNameJSONResponse: gen.InvalidRoomNameJSONResponse(refuse(ctx, invalidRoomName(i18n.ErrorInvalidRoomNameBlank)))}, nil
	case errors.Is(err, service.ErrRoomNameTooLong):
		return gen.RenameRoom422JSONResponse{InvalidRoomNameJSONResponse: gen.InvalidRoomNameJSONResponse(refuse(ctx, invalidRoomName(i18n.ErrorInvalidRoomNameTooLong)))}, nil
	case errors.Is(err, service.ErrRoomNameUnusable):
		return gen.RenameRoom422JSONResponse{InvalidRoomNameJSONResponse: gen.InvalidRoomNameJSONResponse(refuse(ctx, invalidRoomName(i18n.ErrorInvalidRoomNameCharacters)))}, nil
	case errors.Is(err, service.ErrRoomNameTaken):
		return gen.RenameRoom409JSONResponse(refuse(ctx, roomNameTaken())), nil
	case errors.Is(err, service.ErrRoomNotFound):
		return gen.RenameRoom404JSONResponse{RoomNotFoundJSONResponse: gen.RoomNotFoundJSONResponse(refuse(ctx, roomNotFound()))}, nil
	case errors.Is(err, service.ErrRoomsBusy):
		return gen.RenameRoom503JSONResponse{RoomsBusyJSONResponse: gen.RoomsBusyJSONResponse(refuse(ctx, roomsBusy()))}, nil
	case errors.As(err, &tooMany):
		return gen.RenameRoom429JSONResponse{TooManyRequestsJSONResponse: tooManyRooms(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) DeleteRoom(ctx context.Context, req gen.DeleteRoomRequestObject) (gen.DeleteRoomResponseObject, error) {
	err := h.rooms.Delete(ctx, req.RoomId)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.DeleteRoom204Response{}, nil
	case errors.Is(err, service.ErrRoomNotFound):
		return gen.DeleteRoom404JSONResponse{RoomNotFoundJSONResponse: gen.RoomNotFoundJSONResponse(refuse(ctx, roomNotFound()))}, nil
	case errors.Is(err, service.ErrRoomsBusy):
		return gen.DeleteRoom503JSONResponse{RoomsBusyJSONResponse: gen.RoomsBusyJSONResponse(refuse(ctx, roomsBusy()))}, nil
	case errors.As(err, &tooMany):
		return gen.DeleteRoom429JSONResponse{TooManyRequestsJSONResponse: tooManyRooms(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) ReorderRooms(ctx context.Context, req gen.ReorderRoomsRequestObject) (gen.ReorderRoomsResponseObject, error) {
	var body gen.ReorderRoomsRequest
	if req.Body != nil {
		body = *req.Body
	}
	rooms, err := h.rooms.Reorder(ctx, body.RoomIds)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.ReorderRooms200JSONResponse(roomsToAPI(rooms)), nil
	case errors.Is(err, service.ErrRoomsChanged):
		return gen.ReorderRooms409JSONResponse(refuse(ctx, refusal{
			status: http.StatusConflict, code: codeRoomsChanged, field: "/roomIds", id: i18n.ErrorRoomsChanged,
		})), nil
	case errors.Is(err, service.ErrRoomsBusy):
		return gen.ReorderRooms503JSONResponse{RoomsBusyJSONResponse: gen.RoomsBusyJSONResponse(refuse(ctx, roomsBusy()))}, nil
	case errors.As(err, &tooMany):
		return gen.ReorderRooms429JSONResponse{TooManyRequestsJSONResponse: tooManyRooms(ctx, tooMany)}, nil
	}
	return nil, err
}

func roomsBusy() refusal {
	return refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorRoomsBusy}
}

// tooManyRooms is the answer to a member who changes rooms faster than the
// limit allows.
func tooManyRooms(ctx context.Context, e *service.TooManyError) gen.TooManyRequestsJSONResponse {
	return gen.TooManyRequestsJSONResponse{
		Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyRequests, id: i18n.ErrorTooManyRequests}),
		Headers: gen.TooManyRequestsResponseHeaders{RetryAfter: retryAfter(e.RetryAfter)},
	}
}

func invalidRoomName(id i18n.MessageID) refusal {
	return refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: id}
}

func roomNameTaken() refusal {
	return refusal{status: http.StatusConflict, code: codeRoomNameTaken, field: "/name", id: i18n.ErrorRoomNameTaken}
}

func roomNotFound() refusal {
	return refusal{status: http.StatusNotFound, code: codeRoomNotFound, id: i18n.ErrorRoomNotFound}
}

func roomToAPI(r store.Room) gen.Room { return gen.Room{Id: r.ID, Name: r.Name} }

// roomsToAPI is the list in its order; never nil, so that no rooms is [] and
// not null.
func roomsToAPI(rooms []store.Room) gen.Rooms {
	out := make(gen.Rooms, len(rooms))
	for i, r := range rooms {
		out[i] = roomToAPI(r)
	}
	return out
}
