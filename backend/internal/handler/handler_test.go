package handler_test

import (
	"context"
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/appversion"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

type fakeRepo struct{ err error }

func (f fakeRepo) Ping(context.Context) error { return f.err }

func TestGetHealthOK(t *testing.T) {
	h := handler.New(service.NewHealthService(fakeRepo{}, "9.9.9"), nil, nil, nil)
	resp, err := h.GetHealth(t.Context(), gen.GetHealthRequestObject{})
	require.NoError(t, err)
	ok, isOK := resp.(gen.GetHealth200JSONResponse)
	require.True(t, isOK, "unexpected response %#v", resp)
	assert.Equal(t, gen.Ok, ok.Status)
	assert.Equal(t, "9.9.9", ok.Version)
	assert.Equal(t, appversion.Minimum, ok.MinimumAppVersion)
	assert.Equal(t, new(appversion.Recommended), ok.RecommendedAppVersion)
}

func TestGetHealthUnavailable(t *testing.T) {
	h := handler.New(service.NewHealthService(fakeRepo{err: errors.New("down")}, "v"), nil, nil, nil)
	resp, err := h.GetHealth(t.Context(), gen.GetHealthRequestObject{})
	require.NoError(t, err)
	assert.IsType(t, gen.GetHealth503JSONResponse{}, resp)
}

// The live encoder writes each message in the contract's shape, and refuses
// a message it does not know rather than send something else.
func TestEncodeLive(t *testing.T) {
	hello, err := handler.EncodeLive(events.Message{Type: events.TypeHello, Payload: events.Hello{Version: "1.0.0"}})
	require.NoError(t, err)
	assert.JSONEq(t, `{"type":"hello","version":"1.0.0"}`, string(hello))
	ended, err := handler.EncodeLive(events.Message{Type: events.TypeSessionEnded})
	require.NoError(t, err)
	assert.JSONEq(t, `{"type":"session.ended"}`, string(ended))

	for _, m := range []events.Message{
		{Type: "not.a.type"},
		{Type: events.TypeMeUpdated, Payload: "not a member"},
		{Type: events.TypeHello, Payload: "1.0.0"},
	} {
		_, err := handler.EncodeLive(m)
		assert.Error(t, err, "%v", m)
	}
}
