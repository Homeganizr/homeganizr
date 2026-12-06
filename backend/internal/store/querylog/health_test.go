package querylog_test

import (
	"context"
	"errors"
	"log/slog"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store/querylog"
)

type fakeRepo struct {
	err   error
	delay time.Duration
}

func (f fakeRepo) Ping(context.Context) error {
	time.Sleep(f.delay)
	return f.err
}

func TestEveryCallIsLoggedAtDebug(t *testing.T) {
	ctx, rec := logtest.Context(t, t.Context())
	ctx = observability.WithRequestID(ctx, "req-1")
	repo := querylog.NewHealthRepository(fakeRepo{}, querylog.NewQueryLog(time.Hour))

	require.NoError(t, repo.Ping(ctx))

	line := rec.One("repository call")
	assert.Equal(t, "DEBUG", line.Level)
	assert.Equal(t, "health", line.Str(observability.KeyRepository))
	assert.Equal(t, "Ping", line.Str(observability.KeyOperation))
	assert.Equal(t, "ok", line.Str(observability.KeyOutcome))
	assert.Equal(t, "req-1", line.Str(observability.KeyRequestID), "the request id comes from the context")
	assert.Contains(t, line.Attrs, observability.KeyDurationMS)
	assert.Empty(t, rec.Find("slow query"))
}

// An error is an outcome at Debug: it is returned unchanged and logged at
// Error by whoever handles it, never here, and its text is not logged.
func TestAnErrorIsAnOutcomeOnly(t *testing.T) {
	ctx, rec := logtest.Context(t, t.Context())
	boom := errors.New("connection refused to secret-host")
	err := querylog.NewHealthRepository(fakeRepo{err: boom}, querylog.NewQueryLog(time.Hour)).Ping(ctx)

	assert.Same(t, boom, err)
	assert.Equal(t, "error", rec.One("repository call").Str(observability.KeyOutcome))
	assert.Empty(t, rec.AtLevel("ERROR"))
	assert.Empty(t, rec.AtLevel("WARN"))
	assert.NotContains(t, rec.Text(), "secret-host")
}

func TestASlowCallIsAWarnEvenWithDebugOff(t *testing.T) {
	logger, rec := logtest.NewAt(t, slog.LevelInfo)
	ctx := observability.WithLogger(t.Context(), logger)
	repo := querylog.NewHealthRepository(fakeRepo{delay: 20 * time.Millisecond}, querylog.NewQueryLog(5*time.Millisecond))

	require.NoError(t, repo.Ping(ctx))

	line := rec.One("slow query")
	assert.Equal(t, "WARN", line.Level)
	assert.Equal(t, "Ping", line.Str(observability.KeyOperation))
	assert.InDelta(t, 5, line.Attrs["threshold_ms"], 0)
	assert.Empty(t, rec.Find("repository call"), "Debug is off")
	assert.Empty(t, rec.AtLevel("INFO"))
}

func TestNothingIsWrittenAtInfo(t *testing.T) {
	logger, rec := logtest.NewAt(t, slog.LevelInfo)
	ctx := observability.WithLogger(t.Context(), logger)
	repo := querylog.NewHealthRepository(fakeRepo{}, querylog.NewQueryLog(time.Hour))
	require.NoError(t, repo.Ping(ctx))
	require.Error(t, querylog.NewHealthRepository(fakeRepo{err: errors.New("x")}, querylog.NewQueryLog(time.Hour)).Ping(ctx))
	assert.Empty(t, rec.Text())
}

func TestZeroThresholdTurnsTheSlowLineOff(t *testing.T) {
	ctx, rec := logtest.Context(t, t.Context())
	require.NoError(t, querylog.NewHealthRepository(fakeRepo{delay: time.Millisecond}, querylog.NewQueryLog(0)).Ping(ctx))
	assert.Empty(t, rec.Find("slow query"))
}

// With Debug off, the wrapper must not allocate for a call that is not slow.
func TestDebugOffCostsNoAllocation(t *testing.T) {
	logger, _ := logtest.NewAt(t, slog.LevelInfo)
	ctx := observability.WithLogger(t.Context(), logger)
	repo := querylog.NewHealthRepository(fakeRepo{}, querylog.NewQueryLog(time.Hour))
	allocs := testing.AllocsPerRun(100, func() { _ = repo.Ping(ctx) })
	assert.Zero(t, allocs)
}
