package postgres_test

import (
	neturl "net/url"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

var poolCfg = postgres.PoolConfig{
	MaxConns:                 3,
	MaxConnLifetime:          time.Minute,
	StatementTimeout:         750 * time.Millisecond,
	IdleInTransactionTimeout: 1500 * time.Millisecond,
}

func TestPoolAppliesTheConfiguredSessionSettings(t *testing.T) {
	url := testdb.New(t)
	ctx, rec := logtest.Context(t, t.Context())
	pool, err := postgres.NewPool(ctx, url, poolCfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	// Connected: the limits are logged, the DSN is not.
	line := rec.One("database pool connected")
	assert.Equal(t, "INFO", line.Level)
	assert.InDelta(t, 3, line.Attrs["max_conns"], 0)
	assert.Equal(t, "750ms", line.Str("statement_timeout"))
	assert.NotContains(t, rec.Text(), url)
	assert.Equal(t, "DEBUG", rec.One("database ping attempt").Level)
	assert.Empty(t, rec.AtLevel("WARN"))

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

// An unreachable database is retried, each retry a Warn, until the startup
// check's bound; then the error is returned, not logged: whoever gives up
// logs it once.
func TestPoolRetriesAnUnreachableDatabaseThenGivesUp(t *testing.T) {
	// Port 1 refuses connections: no database is needed for this test.
	ctx, rec := logtest.Context(t, t.Context())
	cfg := poolCfg
	cfg.PingTimeout = 900 * time.Millisecond
	_, err := postgres.NewPool(ctx, "postgres://u:secret-pw@127.0.0.1:1/db?sslmode=disable", cfg)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "ping database: gave up after")
	assert.False(t, strings.Contains(err.Error(), "secret-pw"), "the password must not appear in the error")

	retries := rec.Find("database ping failed, retrying")
	require.GreaterOrEqual(t, len(retries), 2)
	assert.Equal(t, "WARN", retries[0].Level)
	assert.InDelta(t, 1, retries[0].Attrs["attempt"], 0)
	assert.GreaterOrEqual(t, len(rec.Find("database ping attempt")), len(retries))
	assert.Empty(t, rec.AtLevel("ERROR"), "the caller logs the failure")
	assert.Empty(t, rec.Find("database pool connected"))
	assert.NotContains(t, rec.Text(), "secret-pw")
}

// A database that answers with an error (here, a wrong password) is not
// retried: waiting will not fix it.
func TestPoolDoesNotRetryAnAnswerThatIsAnError(t *testing.T) {
	url := testdb.New(t)
	u, err := neturl.Parse(url)
	require.NoError(t, err)
	u.User = neturl.UserPassword(u.User.Username(), "wrong-password")
	ctx, rec := logtest.Context(t, t.Context())
	start := time.Now()
	_, err = postgres.NewPool(ctx, u.String(), poolCfg)
	require.Error(t, err)
	assert.Less(t, time.Since(start), 2*time.Second)
	assert.Empty(t, rec.Find("database ping failed, retrying"))
	assert.NotContains(t, rec.Text(), "wrong-password")
}

func TestClosePoolIsLogged(t *testing.T) {
	pool, err := postgres.NewPool(t.Context(), testdb.New(t), poolCfg)
	require.NoError(t, err)
	ctx, rec := logtest.Context(t, t.Context())
	postgres.ClosePool(ctx, pool)
	assert.Equal(t, "INFO", rec.One("database pool closed").Level)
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

// A temporary table the application role creates does not shadow a real one
// for the app's unqualified queries on that connection: pg_temp is searched
// last.
func TestPoolATemporaryTableDoesNotShadowARealOne(t *testing.T) {
	_, appURL := testdb.Migrated(t)
	pool, err := postgres.NewPool(t.Context(), appURL, poolCfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	conn, err := pool.Acquire(t.Context())
	require.NoError(t, err)
	defer conn.Release()
	_, err = conn.Exec(t.Context(), "CREATE TEMPORARY TABLE members (name text)")
	require.NoError(t, err, "PUBLIC keeps TEMPORARY on the database")
	_, err = conn.Exec(t.Context(), "INSERT INTO pg_temp.members VALUES ('SHADOW')")
	require.NoError(t, err)

	var path string
	require.NoError(t, conn.QueryRow(t.Context(), "SHOW search_path").Scan(&path))
	assert.Equal(t, "public, pg_temp", path)
	var n int
	require.NoError(t, conn.QueryRow(t.Context(), "SELECT count(*) FROM members WHERE name = 'SHADOW'").Scan(&n))
	assert.Zero(t, n, "members is public.members, not the temporary table")
}
