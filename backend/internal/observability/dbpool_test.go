package observability_test

import (
	"context"
	"strings"
	"testing"
	"time"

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
	assert.Equal(t, map[string]float64{
		"connections_in_use": 0, "connections_idle": 0, "connections_limit": 1,
		"acquire_waits_total": 0, "acquire_wait_seconds_total": 0,
	}, scrape())

	held, err := pool.Acquire(ctx)
	require.NoError(t, err)
	defer held.Release()
	before := scrape()
	assert.EqualValues(t, 1, before["connections_in_use"])
	assert.Zero(t, before["connections_idle"])

	// A caller that gives up while the only connection is held is excluded.
	waitCtx, stopWaiting := context.WithTimeout(ctx, 25*time.Millisecond)
	defer stopWaiting()
	_, err = pool.Acquire(waitCtx)
	require.ErrorIs(t, err, context.DeadlineExceeded)
	assert.Equal(t, before, scrape())

	// Hold the only connection long enough for an acquisition to queue.
	release := time.AfterFunc(100*time.Millisecond, held.Release)
	defer release.Stop()
	conn, err := pool.Acquire(ctx)
	require.NoError(t, err)
	conn.Release()

	after := scrape()
	stat := pool.Stat()
	assert.EqualValues(t, 0, after["connections_in_use"])
	assert.EqualValues(t, 1, after["connections_idle"])
	assert.EqualValues(t, 1, after["connections_limit"])
	assert.Equal(t, before["acquire_waits_total"]+1, after["acquire_waits_total"])
	assert.EqualValues(t, stat.EmptyAcquireCount(), after["acquire_waits_total"])
	assert.Greater(t, after["acquire_wait_seconds_total"], before["acquire_wait_seconds_total"])
	assert.Equal(t, stat.EmptyAcquireWaitTime().Seconds(), after["acquire_wait_seconds_total"])
	assert.Equal(t, after, scrape(), "scraping does not increment cumulative statistics")
}
