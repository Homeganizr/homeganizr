package handler

import (
	"context"
	"errors"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// errRoomsNotBuilt is what every room operation answers until the rooms are
// served from the backend.
var errRoomsNotBuilt = errors.New("rooms: not built yet")

func (h *Handler) ListRooms(context.Context, gen.ListRoomsRequestObject) (gen.ListRoomsResponseObject, error) {
	return nil, errRoomsNotBuilt
}

func (h *Handler) CreateRoom(context.Context, gen.CreateRoomRequestObject) (gen.CreateRoomResponseObject, error) {
	return nil, errRoomsNotBuilt
}

func (h *Handler) RenameRoom(context.Context, gen.RenameRoomRequestObject) (gen.RenameRoomResponseObject, error) {
	return nil, errRoomsNotBuilt
}

func (h *Handler) DeleteRoom(context.Context, gen.DeleteRoomRequestObject) (gen.DeleteRoomResponseObject, error) {
	return nil, errRoomsNotBuilt
}

func (h *Handler) ReorderRooms(context.Context, gen.ReorderRoomsRequestObject) (gen.ReorderRoomsResponseObject, error) {
	return nil, errRoomsNotBuilt
}
