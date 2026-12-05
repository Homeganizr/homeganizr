package service_test

import (
	"context"
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/service"
)

type fakeRepo struct{ err error }

func (f fakeRepo) Ping(context.Context) error { return f.err }

func TestHealthServiceOK(t *testing.T) {
	got, err := service.NewHealthService(fakeRepo{}, "1.2.3").Check(t.Context())
	require.NoError(t, err)
	assert.Equal(t, "ok", got.Status)
	assert.Equal(t, "1.2.3", got.Version)
}

func TestHealthServiceDatabaseDown(t *testing.T) {
	boom := errors.New("down")
	_, err := service.NewHealthService(fakeRepo{err: boom}, "x").Check(t.Context())
	assert.ErrorIs(t, err, boom)
}
