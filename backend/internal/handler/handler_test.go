package handler_test

import (
	"context"
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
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
}

func TestGetHealthUnavailable(t *testing.T) {
	h := handler.New(service.NewHealthService(fakeRepo{err: errors.New("down")}, "v"), nil, nil, nil)
	resp, err := h.GetHealth(t.Context(), gen.GetHealthRequestObject{})
	require.NoError(t, err)
	assert.IsType(t, gen.GetHealth503JSONResponse{}, resp)
}
