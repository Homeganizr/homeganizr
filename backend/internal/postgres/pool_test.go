package postgres_test

import (
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

var poolCfg = postgres.PoolConfig{
	MaxConns:                 3,
	MaxConnLifetime:          time.Minute,
	StatementTimeout:         750 * time.Millisecond,
	IdleInTransactionTimeout: 1500 * time.Millisecond,
}

func TestPoolAppliesTheConfiguredSessionSettings(t *testing.T) {
	pool, err := postgres.NewPool(t.Context(), testdb.New(t), poolCfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	assert.EqualValues(t, 3, pool.Config().MaxConns)
	var stmt, idle string
	require.NoError(t, pool.QueryRow(t.Context(), "SHOW statement_timeout").Scan(&stmt))
	require.NoError(t, pool.QueryRow(t.Context(), "SHOW idle_in_transaction_session_timeout").Scan(&idle))
	assert.Equal(t, "750ms", stmt)
	assert.Equal(t, "1500ms", idle)
}

func TestPoolStatementTimeoutCancelsASlowQuery(t *testing.T) {
	pool, err := postgres.NewPool(t.Context(), testdb.New(t), poolCfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	_, err = pool.Exec(t.Context(), "SELECT pg_sleep(5)")
	require.Error(t, err)
	assert.Contains(t, err.Error(), "statement timeout")
}

func TestPoolFailsFastOnAnUnreachableDatabase(t *testing.T) {
	// Port 1 refuses connections: no database is needed for this test.
	_, err := postgres.NewPool(t.Context(), "postgres://u:secret-pw@127.0.0.1:1/db?sslmode=disable", poolCfg)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "ping database")
	assert.False(t, strings.Contains(err.Error(), "secret-pw"), "the password must not appear in the error")
}

func TestPoolStartupPingIsBoundedOnAnUnroutableHost(t *testing.T) {
	// 10.255.255.1 is not routed: without a bound the connection attempt
	// hangs for as long as the operating system lets it. No connect_timeout in
	// the URL: the bound must come from the pool itself.
	cfg := poolCfg
	cfg.PingTimeout = 500 * time.Millisecond
	start := time.Now()
	_, err := postgres.NewPool(t.Context(), "postgres://u:secret-pw@10.255.255.1:5432/db?sslmode=disable", cfg)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "ping database")
	assert.Less(t, time.Since(start), 5*time.Second)
}

func TestPoolRejectsAMalformedURL(t *testing.T) {
	_, err := postgres.NewPool(t.Context(), "postgres://u:p@host:notaport/db", poolCfg)
	require.Error(t, err)
	assert.NotContains(t, err.Error(), ":p@")
}
