package handler_test

import (
	"context"
	"encoding/json"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// stubRooms answers every call with what it holds.
type stubRooms struct {
	rooms []store.Room
	room  store.Room
	err   error
}

func (s stubRooms) List(context.Context) ([]store.Room, error)         { return s.rooms, s.err }
func (s stubRooms) Create(context.Context, string) (store.Room, error) { return s.room, s.err }
func (s stubRooms) Rename(context.Context, uuid.UUID, string) (store.Room, error) {
	return s.room, s.err
}
func (s stubRooms) Delete(context.Context, uuid.UUID) error { return s.err }
func (s stubRooms) Reorder(context.Context, []uuid.UUID) ([]store.Room, error) {
	return s.rooms, s.err
}

func roomsHandler(s stubRooms) *handler.Handler {
	return handler.New(nil, nil, nil, nil).WithRooms(s)
}

// errorBody is the Error a response carries, found by encoding it as the
// server does.
func errorBody(t *testing.T, resp any) gen.Error {
	t.Helper()
	raw, err := json.Marshal(resp)
	require.NoError(t, err)
	var e gen.Error
	require.NoError(t, json.Unmarshal(raw, &e))
	return e
}

func TestRoomAnswers(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	kitchen := store.Room{ID: uuid.New(), Name: "Kitchen"}
	hall := store.Room{ID: uuid.New(), Name: "Hall"}
	id := uuid.New()
	one := stubRooms{rooms: []store.Room{kitchen, hall}, room: kitchen}

	t.Run("list", func(t *testing.T) {
		resp, err := roomsHandler(one).ListRooms(ctx, gen.ListRoomsRequestObject{})
		require.NoError(t, err)
		assert.Equal(t, gen.ListRooms200JSONResponse{{Id: kitchen.ID, Name: "Kitchen"}, {Id: hall.ID, Name: "Hall"}}, resp)
	})
	t.Run("an empty list is an empty array", func(t *testing.T) {
		resp, err := roomsHandler(stubRooms{}).ListRooms(ctx, gen.ListRoomsRequestObject{})
		require.NoError(t, err)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.JSONEq(t, `[]`, string(raw))
	})
	t.Run("create", func(t *testing.T) {
		resp, err := roomsHandler(one).CreateRoom(ctx, gen.CreateRoomRequestObject{Body: &gen.CreateRoomRequest{Name: "Kitchen"}})
		require.NoError(t, err)
		assert.Equal(t, gen.CreateRoom201JSONResponse{Id: kitchen.ID, Name: "Kitchen"}, resp)
	})
	t.Run("rename", func(t *testing.T) {
		resp, err := roomsHandler(one).RenameRoom(ctx, gen.RenameRoomRequestObject{RoomId: id, Body: &gen.RenameRoomRequest{Name: "Kitchen"}})
		require.NoError(t, err)
		assert.Equal(t, gen.RenameRoom200JSONResponse{Id: kitchen.ID, Name: "Kitchen"}, resp)
	})
	t.Run("delete", func(t *testing.T) {
		resp, err := roomsHandler(one).DeleteRoom(ctx, gen.DeleteRoomRequestObject{RoomId: id})
		require.NoError(t, err)
		assert.Equal(t, gen.DeleteRoom204Response{}, resp)
	})
	t.Run("reorder", func(t *testing.T) {
		resp, err := roomsHandler(one).ReorderRooms(ctx, gen.ReorderRoomsRequestObject{Body: &gen.ReorderRoomsRequest{RoomIds: []uuid.UUID{hall.ID, kitchen.ID}}})
		require.NoError(t, err)
		assert.Equal(t, gen.ReorderRooms200JSONResponse{{Id: kitchen.ID, Name: "Kitchen"}, {Id: hall.ID, Name: "Hall"}}, resp)
	})

	// Every refusal: its type, code and translated message.
	body := &gen.CreateRoomRequest{Name: "x"}
	rename := &gen.RenameRoomRequest{Name: "x"}
	reorder := &gen.ReorderRoomsRequest{}
	for name, tc := range map[string]struct {
		err  error
		call func(h *handler.Handler) (any, error)
		want any
		code string
		msg  i18n.MessageID
	}{
		"create blank": {err: service.ErrRoomNameBlank, code: "invalid_name", msg: i18n.ErrorInvalidRoomNameBlank, want: gen.CreateRoom422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
			}},
		"create characters": {err: service.ErrRoomNameUnusable, code: "invalid_name", msg: i18n.ErrorInvalidRoomNameCharacters, want: gen.CreateRoom422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
			}},
		"create too long": {err: service.ErrRoomNameTooLong, code: "invalid_name", msg: i18n.ErrorInvalidRoomNameTooLong, want: gen.CreateRoom422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
			}},
		"rename too long": {err: service.ErrRoomNameTooLong, code: "invalid_name", msg: i18n.ErrorInvalidRoomNameTooLong, want: gen.RenameRoom422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenameRoom(ctx, gen.RenameRoomRequestObject{RoomId: id, Body: rename})
			}},
		"create busy": {err: service.ErrRoomsBusy, code: "unavailable", msg: i18n.ErrorRoomsBusy, want: gen.CreateRoom503JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
			}},
		"delete busy": {err: service.ErrRoomsBusy, code: "unavailable", msg: i18n.ErrorRoomsBusy, want: gen.DeleteRoom503JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.DeleteRoom(ctx, gen.DeleteRoomRequestObject{RoomId: id})
			}},
		"reorder busy": {err: service.ErrRoomsBusy, code: "unavailable", msg: i18n.ErrorRoomsBusy, want: gen.ReorderRooms503JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.ReorderRooms(ctx, gen.ReorderRoomsRequestObject{Body: reorder})
			}},
		"create taken": {err: service.ErrRoomNameTaken, code: "room_name_taken", msg: i18n.ErrorRoomNameTaken, want: gen.CreateRoom409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
			}},
		"create too many": {err: service.ErrTooManyRooms, code: "too_many_rooms", msg: i18n.ErrorTooManyRooms, want: gen.CreateRoom409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
			}},
		"rename blank": {err: service.ErrRoomNameBlank, code: "invalid_name", msg: i18n.ErrorInvalidRoomNameBlank, want: gen.RenameRoom422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenameRoom(ctx, gen.RenameRoomRequestObject{RoomId: id, Body: rename})
			}},
		"rename characters": {err: service.ErrRoomNameUnusable, code: "invalid_name", msg: i18n.ErrorInvalidRoomNameCharacters, want: gen.RenameRoom422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenameRoom(ctx, gen.RenameRoomRequestObject{RoomId: id, Body: rename})
			}},
		"rename taken": {err: service.ErrRoomNameTaken, code: "room_name_taken", msg: i18n.ErrorRoomNameTaken, want: gen.RenameRoom409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenameRoom(ctx, gen.RenameRoomRequestObject{RoomId: id, Body: rename})
			}},
		"rename not found": {err: service.ErrRoomNotFound, code: "room_not_found", msg: i18n.ErrorRoomNotFound, want: gen.RenameRoom404JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenameRoom(ctx, gen.RenameRoomRequestObject{RoomId: id, Body: rename})
			}},
		"delete not found": {err: service.ErrRoomNotFound, code: "room_not_found", msg: i18n.ErrorRoomNotFound, want: gen.DeleteRoom404JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.DeleteRoom(ctx, gen.DeleteRoomRequestObject{RoomId: id})
			}},
		"reorder changed": {err: service.ErrRoomsChanged, code: "rooms_changed", msg: i18n.ErrorRoomsChanged, want: gen.ReorderRooms409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.ReorderRooms(ctx, gen.ReorderRoomsRequestObject{Body: reorder})
			}},
	} {
		t.Run(name, func(t *testing.T) {
			resp, err := tc.call(roomsHandler(stubRooms{err: tc.err}))
			require.NoError(t, err)
			assert.IsType(t, tc.want, resp)
			e := errorBody(t, resp)
			assert.Equal(t, tc.code, e.Code)
			assert.Equal(t, i18n.Render(i18n.English, tc.msg, nil), e.Message)
		})
	}

	// A member who changes rooms too fast is told how long to wait.
	wait := &service.TooManyError{Limit: service.LimitRoomWrites, RetryAfter: 1500 * time.Millisecond}
	created, err := roomsHandler(stubRooms{err: wait}).CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
	require.NoError(t, err)
	limited, ok := created.(gen.CreateRoom429JSONResponse)
	require.True(t, ok, "%T", created)
	assert.Equal(t, "too_many_requests", limited.Body.Code)
	assert.Equal(t, 2, *limited.Headers.RetryAfter)
	renamed, err := roomsHandler(stubRooms{err: wait}).RenameRoom(ctx, gen.RenameRoomRequestObject{RoomId: id, Body: rename})
	require.NoError(t, err)
	assert.IsType(t, gen.RenameRoom429JSONResponse{}, renamed)
	deleted, err := roomsHandler(stubRooms{err: wait}).DeleteRoom(ctx, gen.DeleteRoomRequestObject{RoomId: id})
	require.NoError(t, err)
	assert.IsType(t, gen.DeleteRoom429JSONResponse{}, deleted)
	reordered, err := roomsHandler(stubRooms{err: wait}).ReorderRooms(ctx, gen.ReorderRoomsRequestObject{Body: reorder})
	require.NoError(t, err)
	assert.IsType(t, gen.ReorderRooms429JSONResponse{}, reordered)

	// What is not a refusal goes up to the pipeline's internal-error answer.
	boom := errors.New("boom")
	_, err = roomsHandler(stubRooms{err: boom}).CreateRoom(ctx, gen.CreateRoomRequestObject{Body: body})
	assert.ErrorIs(t, err, boom)
	_, err = roomsHandler(stubRooms{err: boom}).RenameRoom(ctx, gen.RenameRoomRequestObject{Body: rename})
	assert.ErrorIs(t, err, boom)
	_, err = roomsHandler(stubRooms{err: boom}).DeleteRoom(ctx, gen.DeleteRoomRequestObject{})
	assert.ErrorIs(t, err, boom)
	_, err = roomsHandler(stubRooms{err: boom}).ReorderRooms(ctx, gen.ReorderRoomsRequestObject{Body: reorder})
	assert.ErrorIs(t, err, boom)
	_, err = roomsHandler(stubRooms{err: boom}).ListRooms(ctx, gen.ListRoomsRequestObject{})
	assert.ErrorIs(t, err, boom)

	// Each refusal is one Warn that names the rule, never a room name.
	warns := logs.AtLevel("WARN")
	require.NotEmpty(t, warns)
	for _, w := range warns {
		assert.Equal(t, "request refused", w.Message)
		assert.NotEmpty(t, w.Str(observability.KeyRule))
	}
}

func TestEncodeLiveRoomsChanged(t *testing.T) {
	raw, err := handler.EncodeLive(events.Message{Type: events.TypeRoomsChanged})
	require.NoError(t, err)
	assert.JSONEq(t, `{"type":"rooms.changed"}`, string(raw), "a signal with no list")
}
