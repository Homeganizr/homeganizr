package mcp

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"slices"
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

// fakePlaces is a household's places in memory, behind the place service's
// interface; it refuses what the service would, of what this test asks.
type fakePlaces struct{ places []store.Place }

func (f *fakePlaces) List(context.Context) ([]store.Place, error) { return f.places, nil }

func (f *fakePlaces) find(id uuid.UUID) int {
	return slices.IndexFunc(f.places, func(p store.Place) bool { return p.ID == id })
}

func (f *fakePlaces) Create(_ context.Context, parent uuid.UUID, name string) (store.Place, error) {
	for _, p := range f.places {
		if p.Name == name {
			return store.Place{}, service.ErrPlaceNameTaken
		}
	}
	p := store.Place{ID: uuid.New(), ParentID: &parent, Name: name}
	f.places = append(f.places, p)
	return p, nil
}

func (f *fakePlaces) Rename(_ context.Context, id uuid.UUID, name string) (store.Place, error) {
	i := f.find(id)
	if i < 0 {
		return store.Place{}, service.ErrPlaceNotFound
	}
	f.places[i].Name = name
	return f.places[i], nil
}

func (f *fakePlaces) Move(_ context.Context, id, parent uuid.UUID) (store.Place, error) {
	i := f.find(id)
	if id == parent {
		return store.Place{}, service.ErrPlaceInsideItself
	}
	f.places[i].ParentID = &parent
	return f.places[i], nil
}

func (f *fakePlaces) Delete(_ context.Context, id uuid.UUID) error {
	i := f.find(id)
	if i < 0 {
		return service.ErrPlaceNotFound
	}
	f.places = slices.Delete(f.places, i, i+1)
	return nil
}

func (f *fakePlaces) Reorder(_ context.Context, _ uuid.UUID, order []uuid.UUID) ([]store.Place, error) {
	if len(order) != len(f.places) {
		return nil, service.ErrPlacesChanged
	}
	var out []store.Place
	for _, id := range order {
		out = append(out, f.places[f.find(id)])
	}
	f.places = out
	return out, nil
}

// The place tools call the same service as the HTTP operations, as the
// member the request is identified as.
func TestPlaceToolsCallThePlaceService(t *testing.T) {
	id := auth.Identity{MemberID: uuid.New(), HouseholdID: uuid.New(), Language: "en"}
	h, err := api.NewHandler(handler.New(stubHealth{}, nil, nil, nil).WithPlaces(&fakePlaces{}), api.PipelineConfig{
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

	home := uuid.NewString()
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

	res := call("create_place", map[string]any{"body": map[string]any{"parent_id": home, "name": "Kitchen"}})
	require.False(t, res.IsError, "%+v", res.Content)
	var kitchen struct{ ID, Name string }
	require.NoError(t, json.Unmarshal(structured(res), &kitchen))
	assert.Equal(t, "Kitchen", kitchen.Name)
	call("create_place", map[string]any{"body": map[string]any{"parent_id": home, "name": "Hall"}})

	res = call("list_places", map[string]any{})
	require.False(t, res.IsError)
	var listed []struct{ ID, Name string }
	require.NoError(t, json.Unmarshal(structured(res), &listed))
	require.Len(t, listed, 2)
	assert.Equal(t, "Hall", listed[1].Name)

	res = call("rename_place", map[string]any{"placeId": kitchen.ID, "body": map[string]any{"name": "Cuisine"}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.JSONEq(t, `{"id":"`+kitchen.ID+`","parent_id":"`+home+`","name":"Cuisine"}`, string(structured(res)))

	res = call("reorder_places", map[string]any{"placeId": home, "body": map[string]any{"place_ids": []string{listed[1].ID, kitchen.ID}}})
	require.False(t, res.IsError, "%+v", res.Content)
	require.NoError(t, json.Unmarshal(structured(res), &listed))
	assert.Equal(t, "Hall", listed[0].Name)

	// A refusal is an error result with the contract's code.
	res = call("create_place", map[string]any{"body": map[string]any{"parent_id": home, "name": "Hall"}})
	assert.True(t, res.IsError)
	assert.JSONEq(t, `{"code":"place_name_taken","message":"There's already a place with that name there."}`, string(structured(res)))
	res = call("reorder_places", map[string]any{"placeId": home, "body": map[string]any{"place_ids": []string{kitchen.ID}}})
	assert.True(t, res.IsError)
	assert.Contains(t, string(structured(res)), `"places_changed"`)

	res = call("move_place", map[string]any{"placeId": kitchen.ID, "body": map[string]any{"parent_id": listed[0].ID}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.JSONEq(t, `{"id":"`+kitchen.ID+`","parent_id":"`+listed[0].ID+`","name":"Cuisine"}`, string(structured(res)))
	res = call("move_place", map[string]any{"placeId": kitchen.ID, "body": map[string]any{"parent_id": kitchen.ID}})
	assert.True(t, res.IsError)
	assert.Contains(t, string(structured(res)), `"place_inside_itself"`)

	res = call("delete_place", map[string]any{"placeId": kitchen.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	res = call("delete_place", map[string]any{"placeId": kitchen.ID})
	assert.True(t, res.IsError)
	assert.Contains(t, string(structured(res)), `"place_not_found"`)
}
