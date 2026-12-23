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

// stubPlaces answers every call with what it holds.
type stubPlaces struct {
	places []store.Place
	place  store.Place
	err    error
}

func (s stubPlaces) List(context.Context) ([]store.Place, error) { return s.places, s.err }
func (s stubPlaces) Create(context.Context, uuid.UUID, string) (store.Place, error) {
	return s.place, s.err
}
func (s stubPlaces) Rename(context.Context, uuid.UUID, string) (store.Place, error) {
	return s.place, s.err
}
func (s stubPlaces) Move(context.Context, uuid.UUID, uuid.UUID) (store.Place, error) {
	return s.place, s.err
}
func (s stubPlaces) Delete(context.Context, uuid.UUID) error { return s.err }
func (s stubPlaces) Reorder(context.Context, uuid.UUID, []uuid.UUID) ([]store.Place, error) {
	return s.places, s.err
}

func placesHandler(s stubPlaces) *handler.Handler {
	return handler.New(nil, nil, nil, nil).WithPlaces(s)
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

func TestPlaceAnswers(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	home := uuid.New()
	kitchen := store.Place{ID: uuid.New(), ParentID: &home, Name: "Kitchen"}
	hall := store.Place{ID: uuid.New(), ParentID: &home, Name: "Hall"}
	id := uuid.New()
	one := stubPlaces{places: []store.Place{kitchen, hall}, place: kitchen}

	t.Run("list", func(t *testing.T) {
		resp, err := placesHandler(one).ListPlaces(ctx, gen.ListPlacesRequestObject{})
		require.NoError(t, err)
		assert.Equal(t, gen.ListPlaces200JSONResponse{{Id: kitchen.ID, ParentId: &home, Name: "Kitchen"}, {Id: hall.ID, ParentId: &home, Name: "Hall"}}, resp)
	})
	t.Run("an empty list is an empty array", func(t *testing.T) {
		resp, err := placesHandler(stubPlaces{}).ListPlaces(ctx, gen.ListPlacesRequestObject{})
		require.NoError(t, err)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.JSONEq(t, `[]`, string(raw))
	})
	t.Run("create", func(t *testing.T) {
		resp, err := placesHandler(one).CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: &gen.CreatePlaceRequest{Name: "Kitchen"}})
		require.NoError(t, err)
		assert.Equal(t, gen.CreatePlace201JSONResponse{Id: kitchen.ID, ParentId: &home, Name: "Kitchen"}, resp)
	})
	t.Run("rename", func(t *testing.T) {
		resp, err := placesHandler(one).RenamePlace(ctx, gen.RenamePlaceRequestObject{PlaceId: id, Body: &gen.RenamePlaceRequest{Name: "Kitchen"}})
		require.NoError(t, err)
		assert.Equal(t, gen.RenamePlace200JSONResponse{Id: kitchen.ID, ParentId: &home, Name: "Kitchen"}, resp)
	})
	t.Run("move", func(t *testing.T) {
		resp, err := placesHandler(one).MovePlace(ctx, gen.MovePlaceRequestObject{PlaceId: id, Body: &gen.MovePlaceRequest{ParentId: home}})
		require.NoError(t, err)
		assert.Equal(t, gen.MovePlace200JSONResponse{Id: kitchen.ID, ParentId: &home, Name: "Kitchen"}, resp)
	})
	t.Run("delete", func(t *testing.T) {
		resp, err := placesHandler(one).DeletePlace(ctx, gen.DeletePlaceRequestObject{PlaceId: id})
		require.NoError(t, err)
		assert.Equal(t, gen.DeletePlace204Response{}, resp)
	})
	t.Run("reorder", func(t *testing.T) {
		resp, err := placesHandler(one).ReorderPlaces(ctx, gen.ReorderPlacesRequestObject{Body: &gen.ReorderPlacesRequest{PlaceIds: []uuid.UUID{hall.ID, kitchen.ID}}})
		require.NoError(t, err)
		assert.Equal(t, gen.ReorderPlaces200JSONResponse{{Id: kitchen.ID, ParentId: &home, Name: "Kitchen"}, {Id: hall.ID, ParentId: &home, Name: "Hall"}}, resp)
	})

	// Every refusal: its type, code and translated message.
	body := &gen.CreatePlaceRequest{Name: "x"}
	rename := &gen.RenamePlaceRequest{Name: "x"}
	reorder := &gen.ReorderPlacesRequest{}
	move := func(h *handler.Handler) (any, error) {
		return h.MovePlace(ctx, gen.MovePlaceRequestObject{PlaceId: id, Body: &gen.MovePlaceRequest{ParentId: home}})
	}
	remove := func(h *handler.Handler) (any, error) {
		return h.DeletePlace(ctx, gen.DeletePlaceRequestObject{PlaceId: id})
	}
	for name, tc := range map[string]struct {
		err  error
		call func(h *handler.Handler) (any, error)
		want any
		code string
		msg  i18n.MessageID
	}{
		"create blank": {err: service.ErrPlaceNameBlank, code: "invalid_name", msg: i18n.ErrorInvalidPlaceNameBlank, want: gen.CreatePlace422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"create characters": {err: service.ErrPlaceNameUnusable, code: "invalid_name", msg: i18n.ErrorInvalidPlaceNameCharacters, want: gen.CreatePlace422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"create too long": {err: service.ErrPlaceNameTooLong, code: "invalid_name", msg: i18n.ErrorInvalidPlaceNameTooLong, want: gen.CreatePlace422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"rename too long": {err: service.ErrPlaceNameTooLong, code: "invalid_name", msg: i18n.ErrorInvalidPlaceNameTooLong, want: gen.RenamePlace422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenamePlace(ctx, gen.RenamePlaceRequestObject{PlaceId: id, Body: rename})
			}},
		"create busy": {err: service.ErrPlacesBusy, code: "unavailable", msg: i18n.ErrorPlacesBusy, want: gen.CreatePlace503JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"delete busy": {err: service.ErrPlacesBusy, code: "unavailable", msg: i18n.ErrorPlacesBusy, want: gen.DeletePlace503JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.DeletePlace(ctx, gen.DeletePlaceRequestObject{PlaceId: id})
			}},
		"reorder busy": {err: service.ErrPlacesBusy, code: "unavailable", msg: i18n.ErrorPlacesBusy, want: gen.ReorderPlaces503JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.ReorderPlaces(ctx, gen.ReorderPlacesRequestObject{Body: reorder})
			}},
		"create taken": {err: service.ErrPlaceNameTaken, code: "place_name_taken", msg: i18n.ErrorPlaceNameTaken, want: gen.CreatePlace409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"create too many": {err: service.ErrTooManyPlaces, code: "too_many_places", msg: i18n.ErrorTooManyPlaces, want: gen.CreatePlace409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"rename blank": {err: service.ErrPlaceNameBlank, code: "invalid_name", msg: i18n.ErrorInvalidPlaceNameBlank, want: gen.RenamePlace422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenamePlace(ctx, gen.RenamePlaceRequestObject{PlaceId: id, Body: rename})
			}},
		"rename characters": {err: service.ErrPlaceNameUnusable, code: "invalid_name", msg: i18n.ErrorInvalidPlaceNameCharacters, want: gen.RenamePlace422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenamePlace(ctx, gen.RenamePlaceRequestObject{PlaceId: id, Body: rename})
			}},
		"rename taken": {err: service.ErrPlaceNameTaken, code: "place_name_taken", msg: i18n.ErrorPlaceNameTaken, want: gen.RenamePlace409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenamePlace(ctx, gen.RenamePlaceRequestObject{PlaceId: id, Body: rename})
			}},
		"rename not found": {err: service.ErrPlaceNotFound, code: "place_not_found", msg: i18n.ErrorPlaceNotFound, want: gen.RenamePlace404JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.RenamePlace(ctx, gen.RenamePlaceRequestObject{PlaceId: id, Body: rename})
			}},
		"delete not found": {err: service.ErrPlaceNotFound, code: "place_not_found", msg: i18n.ErrorPlaceNotFound, want: gen.DeletePlace404JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.DeletePlace(ctx, gen.DeletePlaceRequestObject{PlaceId: id})
			}},
		"create no parent": {err: service.ErrParentNotFound, code: "parent_not_found", msg: i18n.ErrorParentNotFound, want: gen.CreatePlace422JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"create too deep": {err: service.ErrPlaceTooDeep, code: "place_too_deep", msg: i18n.ErrorPlaceTooDeep, want: gen.CreatePlace409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
			}},
		"move not found": {err: service.ErrPlaceNotFound, code: "place_not_found", msg: i18n.ErrorPlaceNotFound, want: gen.MovePlace404JSONResponse{}, call: move},
		"move no parent": {err: service.ErrParentNotFound, code: "parent_not_found", msg: i18n.ErrorParentNotFound, want: gen.MovePlace422JSONResponse{}, call: move},
		"move inside":    {err: service.ErrPlaceInsideItself, code: "place_inside_itself", msg: i18n.ErrorPlaceInsideItself, want: gen.MovePlace409JSONResponse{}, call: move},
		"move too deep":  {err: service.ErrPlaceTooDeep, code: "place_too_deep", msg: i18n.ErrorPlaceTooDeep, want: gen.MovePlace409JSONResponse{}, call: move},
		"move Home":      {err: service.ErrHomeIsFixed, code: "home_is_fixed", msg: i18n.ErrorHomeIsFixed, want: gen.MovePlace409JSONResponse{}, call: move},
		"move busy":      {err: service.ErrPlacesBusy, code: "unavailable", msg: i18n.ErrorPlacesBusy, want: gen.MovePlace503JSONResponse{}, call: move},
		"delete Home":    {err: service.ErrHomeIsFixed, code: "home_is_fixed", msg: i18n.ErrorHomeIsFixed, want: gen.DeletePlace409JSONResponse{}, call: remove},
		"delete clash":   {err: service.ErrMovedUpNameTaken, code: "moved_up_name_taken", msg: i18n.ErrorMovedUpNameTaken, want: gen.DeletePlace409JSONResponse{}, call: remove},
		"reorder missing": {err: service.ErrPlaceNotFound, code: "place_not_found", msg: i18n.ErrorPlaceNotFound, want: gen.ReorderPlaces404JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.ReorderPlaces(ctx, gen.ReorderPlacesRequestObject{PlaceId: id, Body: reorder})
			}},
		"reorder changed": {err: service.ErrPlacesChanged, code: "places_changed", msg: i18n.ErrorPlacesChanged, want: gen.ReorderPlaces409JSONResponse{},
			call: func(h *handler.Handler) (any, error) {
				return h.ReorderPlaces(ctx, gen.ReorderPlacesRequestObject{Body: reorder})
			}},
	} {
		t.Run(name, func(t *testing.T) {
			resp, err := tc.call(placesHandler(stubPlaces{err: tc.err}))
			require.NoError(t, err)
			assert.IsType(t, tc.want, resp)
			e := errorBody(t, resp)
			assert.Equal(t, tc.code, e.Code)
			assert.Equal(t, i18n.Render(i18n.English, tc.msg, nil), e.Message)
		})
	}

	// A member who changes places too fast is told how long to wait.
	wait := &service.TooManyError{Limit: service.LimitPlaceWrites, RetryAfter: 1500 * time.Millisecond}
	created, err := placesHandler(stubPlaces{err: wait}).CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
	require.NoError(t, err)
	limited, ok := created.(gen.CreatePlace429JSONResponse)
	require.True(t, ok, "%T", created)
	assert.Equal(t, "too_many_requests", limited.Body.Code)
	assert.Equal(t, 2, *limited.Headers.RetryAfter)
	renamed, err := placesHandler(stubPlaces{err: wait}).RenamePlace(ctx, gen.RenamePlaceRequestObject{PlaceId: id, Body: rename})
	require.NoError(t, err)
	assert.IsType(t, gen.RenamePlace429JSONResponse{}, renamed)
	deleted, err := placesHandler(stubPlaces{err: wait}).DeletePlace(ctx, gen.DeletePlaceRequestObject{PlaceId: id})
	require.NoError(t, err)
	assert.IsType(t, gen.DeletePlace429JSONResponse{}, deleted)
	reordered, err := placesHandler(stubPlaces{err: wait}).ReorderPlaces(ctx, gen.ReorderPlacesRequestObject{Body: reorder})
	require.NoError(t, err)
	assert.IsType(t, gen.ReorderPlaces429JSONResponse{}, reordered)

	movedFast, err := placesHandler(stubPlaces{err: wait}).MovePlace(ctx, gen.MovePlaceRequestObject{PlaceId: id})
	require.NoError(t, err)
	assert.IsType(t, gen.MovePlace429JSONResponse{}, movedFast)

	// What is not a refusal goes up to the pipeline's internal-error answer.
	boom := errors.New("boom")
	_, err = placesHandler(stubPlaces{err: boom}).CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: body})
	assert.ErrorIs(t, err, boom)
	_, err = placesHandler(stubPlaces{err: boom}).RenamePlace(ctx, gen.RenamePlaceRequestObject{Body: rename})
	assert.ErrorIs(t, err, boom)
	_, err = placesHandler(stubPlaces{err: boom}).DeletePlace(ctx, gen.DeletePlaceRequestObject{})
	assert.ErrorIs(t, err, boom)
	_, err = placesHandler(stubPlaces{err: boom}).ReorderPlaces(ctx, gen.ReorderPlacesRequestObject{Body: reorder})
	assert.ErrorIs(t, err, boom)
	_, err = placesHandler(stubPlaces{err: boom}).ListPlaces(ctx, gen.ListPlacesRequestObject{})
	assert.ErrorIs(t, err, boom)

	_, err = placesHandler(stubPlaces{err: boom}).MovePlace(ctx, gen.MovePlaceRequestObject{})
	assert.ErrorIs(t, err, boom)

	// Each refusal is one Warn that names the rule, never a place name.
	warns := logs.AtLevel("WARN")
	require.NotEmpty(t, warns)
	for _, w := range warns {
		assert.Equal(t, "request refused", w.Message)
		assert.NotEmpty(t, w.Str(observability.KeyRule))
	}
}

// A taken name is logged for the field the request has: a move sends a
// parent and no name.
func TestATakenPlaceNameIsLoggedForTheFieldSent(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	h := placesHandler(stubPlaces{err: service.ErrPlaceNameTaken})
	_, err := h.CreatePlace(ctx, gen.CreatePlaceRequestObject{Body: &gen.CreatePlaceRequest{Name: "x"}})
	require.NoError(t, err)
	_, err = h.RenamePlace(ctx, gen.RenamePlaceRequestObject{Body: &gen.RenamePlaceRequest{Name: "x"}})
	require.NoError(t, err)
	_, err = h.MovePlace(ctx, gen.MovePlaceRequestObject{Body: &gen.MovePlaceRequest{ParentId: uuid.New()}})
	require.NoError(t, err)
	var fields []string
	for _, l := range logs.Find("request refused") {
		fields = append(fields, l.Str(observability.KeyField))
	}
	assert.Equal(t, []string{"/name", "/name", "/parent_id"}, fields)
}

func TestEncodeLivePlacesChanged(t *testing.T) {
	raw, err := handler.EncodeLive(events.Message{Type: events.TypePlacesChanged})
	require.NoError(t, err)
	assert.JSONEq(t, `{"type":"places.changed"}`, string(raw), "a signal with no list")
}
