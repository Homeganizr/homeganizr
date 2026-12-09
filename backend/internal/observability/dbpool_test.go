package observability_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

func TestDBPoolMetricsTrackConnectionsAndSuccessfulWaits(t *testing.T) {
	cfg, err := pgxpool.ParseConfig(testdb.New(t))
	require.NoError(t, err)
	cfg.MaxConns = 1
	connecting := make(chan struct{}, 1)
	allowConnect := make(chan struct{})
	cfg.BeforeConnect = func(ctx context.Context, _ *pgx.ConnConfig) error {
		select {
		case connecting <- struct{}{}:
		default:
		}
		select {
		case <-allowConnect:
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
	defer cancel()
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	reg := prometheus.NewPedanticRegistry()
	observability.RegisterDBPoolMetrics(reg, pool)

	scrape := func() map[string]float64 {
		families, err := reg.Gather()
		require.NoError(t, err)
		values := make(map[string]float64, len(families))
		for _, family := range families {
			require.Len(t, family.Metric, 1)
			metric := family.Metric[0]
			require.Empty(t, metric.Label)
			name := strings.TrimPrefix(family.GetName(), "homeganizr_db_pool_")
			if strings.HasSuffix(name, "_total") {
				require.NotNil(t, metric.Counter)
				values[name] = metric.Counter.GetValue()
			} else {
				require.NotNil(t, metric.Gauge)
				values[name] = metric.Gauge.GetValue()
			}
		}
		return values
	}
	empty := map[string]float64{
		"connections_in_use": 0, "connections_idle": 0, "connections_limit": 1,
		"acquire_waits_total": 0, "acquire_wait_seconds_total": 0,
	}
	assert.Equal(t, empty, scrape())

	// The first checkout waits for a connection to be constructed. Keep
	// construction paused until we have scraped the in-progress checkout.
	noop := func(*pgxpool.Conn) error { return nil }
	acquired := make(chan error, 1)
	go func() { acquired <- pool.AcquireFunc(ctx, noop) }()
	select {
	case <-connecting:
	case err := <-acquired:
		t.Fatalf("checkout returned before connection construction: %v", err)
	case <-ctx.Done():
		t.Fatal("checkout did not start connection construction")
	}
	assert.Equal(t, empty, scrape())
	close(allowConnect)
	require.NoError(t, <-acquired)

	after := scrape()
	stat := pool.Stat()
	assert.EqualValues(t, 0, after["connections_in_use"])
	assert.EqualValues(t, 1, after["connections_idle"])
	assert.EqualValues(t, 1, after["connections_limit"])
	assert.EqualValues(t, 1, after["acquire_waits_total"])
	assert.EqualValues(t, stat.EmptyAcquireCount(), after["acquire_waits_total"])
	assert.Positive(t, after["acquire_wait_seconds_total"])
	assert.Equal(t, stat.EmptyAcquireWaitTime().Seconds(), after["acquire_wait_seconds_total"])
	assert.Equal(t, after, scrape(), "scraping does not increment cumulative statistics")

	// An immediate checkout from the warm pool leaves both wait counters
	// unchanged, including while a second caller waits and then cancels.
	require.NoError(t, pool.AcquireFunc(ctx, func(*pgxpool.Conn) error {
		held := scrape()
		assert.EqualValues(t, 1, held["connections_in_use"])
		assert.Zero(t, held["connections_idle"])
		assert.Equal(t, after["acquire_waits_total"], held["acquire_waits_total"], "warm checkout must not increment wait count")
		assert.Equal(t, after["acquire_wait_seconds_total"], held["acquire_wait_seconds_total"], "warm checkout must not increment wait time")

		waitCtx, stopWaiting := context.WithTimeout(ctx, 25*time.Millisecond)
		defer stopWaiting()
		require.ErrorIs(t, pool.AcquireFunc(waitCtx, noop), context.DeadlineExceeded)
		assert.Equal(t, held, scrape(), "a canceled checkout while the pool is full does not affect the metrics")
		return nil
	}))
	assert.Equal(t, after, scrape())
}
