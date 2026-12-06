package mcp

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// fakeRooms is a household's rooms in memory, behind the room service's
// interface; it refuses what the service would.
type fakeRooms struct{ rooms []store.Room }

func (f *fakeRooms) List(context.Context) ([]store.Room, error) { return f.rooms, nil }

func (f *fakeRooms) Create(_ context.Context, name string) (store.Room, error) {
	for _, r := range f.rooms {
		if r.Name == name {
			return store.Room{}, service.ErrRoomNameTaken
		}
	}
	r := store.Room{ID: uuid.New(), Name: name}
	f.rooms = append(f.rooms, r)
	return r, nil
}

func (f *fakeRooms) Rename(_ context.Context, id uuid.UUID, name string) (store.Room, error) {
	for i, r := range f.rooms {
		if r.ID == id {
			f.rooms[i].Name = name
			return f.rooms[i], nil
		}
	}
	return store.Room{}, service.ErrRoomNotFound
}

func (f *fakeRooms) Delete(_ context.Context, id uuid.UUID) error {
	for i, r := range f.rooms {
		if r.ID == id {
			f.rooms = append(f.rooms[:i], f.rooms[i+1:]...)
			return nil
		}
	}
	return service.ErrRoomNotFound
}

func (f *fakeRooms) Reorder(_ context.Context, order []uuid.UUID) ([]store.Room, error) {
	if len(order) != len(f.rooms) {
		return nil, service.ErrRoomsChanged
	}
	byID := map[uuid.UUID]store.Room{}
	for _, r := range f.rooms {
		byID[r.ID] = r
	}
	var out []store.Room
	for _, id := range order {
		r, ok := byID[id]
		if !ok {
			return nil, service.ErrRoomsChanged
		}
		out = append(out, r)
	}
	f.rooms = out
	return out, nil
}

// The room tools call the same service as the HTTP operations, as the
// member the request is identified as.
func TestRoomToolsCallTheRoomService(t *testing.T) {
	id := auth.Identity{MemberID: uuid.New(), HouseholdID: uuid.New(), Language: "en"}
	h, err := api.NewHandler(handler.New(stubHealth{}, nil, nil, nil).WithRooms(&fakeRooms{}), api.PipelineConfig{
		MaxBodyBytes: 1 << 20, Authenticator: oneMember{id: id}, Carriers: []api.Carrier{everyRequest{}},
	})
	require.NoError(t, err)
	srv, err := New(Config{API: h, Logger: logtest.Discard()})
	require.NoError(t, err)
	ts := httptest.NewServer(srv.Handler())
	t.Cleanup(ts.Close)
	session, err := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil).
		Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })

	call := func(name string, args map[string]any) *sdk.CallToolResult {
		t.Helper()
		res, err := session.CallTool(t.Context(), &sdk.CallToolParams{Name: name, Arguments: args})
		require.NoError(t, err)
		return res
	}
	// The body is the text result; only an object is also structured
	// content (a list is text alone).
	structured := func(res *sdk.CallToolResult) []byte {
		t.Helper()
		require.NotEmpty(t, res.Content)
		text, ok := res.Content[0].(*sdk.TextContent)
		require.True(t, ok)
		return []byte(text.Text)
	}

	res := call("create_room", map[string]any{"body": map[string]any{"name": "Kitchen"}})
	require.False(t, res.IsError, "%+v", res.Content)
	var kitchen struct{ ID, Name string }
	require.NoError(t, json.Unmarshal(structured(res), &kitchen))
	assert.Equal(t, "Kitchen", kitchen.Name)
	call("create_room", map[string]any{"body": map[string]any{"name": "Hall"}})

	res = call("list_rooms", map[string]any{})
	require.False(t, res.IsError)
	var listed []struct{ ID, Name string }
	require.NoError(t, json.Unmarshal(structured(res), &listed))
	require.Len(t, listed, 2)
	assert.Equal(t, "Hall", listed[1].Name)

	res = call("rename_room", map[string]any{"roomId": kitchen.ID, "body": map[string]any{"name": "Cuisine"}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.JSONEq(t, `{"id":"`+kitchen.ID+`","name":"Cuisine"}`, string(structured(res)))

	res = call("reorder_rooms", map[string]any{"body": map[string]any{"roomIds": []string{listed[1].ID, kitchen.ID}}})
	require.False(t, res.IsError, "%+v", res.Content)
	require.NoError(t, json.Unmarshal(structured(res), &listed))
	assert.Equal(t, "Hall", listed[0].Name)

	// A refusal is an error result with the contract's code.
	res = call("create_room", map[string]any{"body": map[string]any{"name": "Hall"}})
	assert.True(t, res.IsError)
	assert.JSONEq(t, `{"code":"room_name_taken","message":"You already have a room with that name."}`, string(structured(res)))
	res = call("reorder_rooms", map[string]any{"body": map[string]any{"roomIds": []string{kitchen.ID}}})
	assert.True(t, res.IsError)
	assert.Contains(t, string(structured(res)), `"rooms_changed"`)

	res = call("delete_room", map[string]any{"roomId": kitchen.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	res = call("delete_room", map[string]any{"roomId": kitchen.ID})
	assert.True(t, res.IsError)
	assert.Contains(t, string(structured(res)), `"room_not_found"`)
}
