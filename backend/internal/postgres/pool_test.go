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
	_, err := postgres.NewPool(t.Context(), "postgres://u:secret-pw@127.0.0.1:1/db?sslmode=disable&connect_timeout=2", poolCfg)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "ping database")
	assert.False(t, strings.Contains(err.Error(), "secret-pw"), "the password must not appear in the error")
}

func TestPoolRejectsAMalformedURL(t *testing.T) {
	_, err := postgres.NewPool(t.Context(), "postgres://u:p@host:notaport/db", poolCfg)
	require.Error(t, err)
	assert.NotContains(t, err.Error(), ":p@")
}
