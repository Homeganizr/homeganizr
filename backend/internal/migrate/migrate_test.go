package migrate_test

import (
	"bytes"
	"io"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/pressly/goose/v3/lock"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/migrate"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

func run(t *testing.T, url string, a migrate.Action) string {
	t.Helper()
	var out bytes.Buffer
	require.NoError(t, migrate.Run(t.Context(), url, a, &out))
	return out.String()
}

func TestUpDownUp(t *testing.T) {
	url := testdb.New(t)
	assert.Contains(t, run(t, url, migrate.Up), "applied")
	assert.Contains(t, run(t, url, migrate.Up), "no migrations to apply")
	assert.Contains(t, run(t, url, migrate.Down), "reverted")
	assert.Contains(t, run(t, url, migrate.Up), "applied")
}

func TestDownWithNothingAppliedIsNotAFault(t *testing.T) {
	url := testdb.New(t)
	assert.Equal(t, "no migration to revert\n", run(t, url, migrate.Down))
	run(t, url, migrate.Up)
	run(t, url, migrate.Down)
	assert.Equal(t, "no migration to revert\n", run(t, url, migrate.Down))
}

func TestConcurrentRunsApplyEachMigrationOnce(t *testing.T) {
	url := testdb.New(t)
	const runners = 6
	var (
		wg   sync.WaitGroup
		mu   sync.Mutex
		outs []string
		errs []error
	)
	for range runners {
		wg.Go(func() {
			var out bytes.Buffer
			err := migrate.Run(t.Context(), url, migrate.Up, &out)
			mu.Lock()
			defer mu.Unlock()
			outs = append(outs, out.String())
			errs = append(errs, err)
		})
	}
	wg.Wait()
	for _, err := range errs {
		require.NoError(t, err)
	}
	applied := 0
	for _, o := range outs {
		applied += strings.Count(o, "applied ")
	}
	assert.Equal(t, 1, applied, "exactly one runner applies the placeholder migration: %v", outs)

	db, err := migrate.OpenDB(url, migrate.LockTimeout)
	require.NoError(t, err)
	defer func() { _ = db.Close() }()
	var rows int
	require.NoError(t, db.QueryRowContext(t.Context(), "SELECT count(*) FROM goose_db_version WHERE version_id = 1").Scan(&rows))
	assert.Equal(t, 1, rows, "the version is recorded once")
}

// The advisory lock is what serialises runners: while another session holds
// it, a run does not start migrating.
func TestRunWaitsForTheAdvisoryLock(t *testing.T) {
	if testing.Short() {
		t.Skip("waits for goose's 5s lock retry")
	}
	url := testdb.New(t)
	holder, err := migrate.OpenDB(url, time.Minute)
	require.NoError(t, err)
	defer func() { _ = holder.Close() }()
	conn, err := holder.Conn(t.Context())
	require.NoError(t, err)
	defer func() { _ = conn.Close() }()
	_, err = conn.ExecContext(t.Context(), "SELECT pg_advisory_lock($1)", lock.DefaultLockID)
	require.NoError(t, err)

	done := make(chan error, 1)
	go func() { done <- migrate.Run(t.Context(), url, migrate.Up, io.Discard) }()

	select {
	case err := <-done:
		t.Fatalf("Run finished while the lock was held: %v", err)
	case <-time.After(1500 * time.Millisecond):
	}
	_, err = conn.ExecContext(t.Context(), "SELECT pg_advisory_unlock($1)", lock.DefaultLockID)
	require.NoError(t, err)
	select {
	case err := <-done:
		require.NoError(t, err)
	case <-time.After(15 * time.Second):
		t.Fatal("Run did not finish after the lock was released")
	}
}

func TestLockTimeoutStopsAMigrationWaitingForALock(t *testing.T) {
	url := testdb.New(t)
	run(t, url, migrate.Up)

	// Another session holds a lock on the table.
	holder, err := migrate.OpenDB(url, time.Minute)
	require.NoError(t, err)
	defer func() { _ = holder.Close() }()
	tx, err := holder.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), "LOCK TABLE app_meta IN ACCESS EXCLUSIVE MODE")
	require.NoError(t, err)

	migrating, err := migrate.OpenDB(url, 300*time.Millisecond)
	require.NoError(t, err)
	defer func() { _ = migrating.Close() }()
	start := time.Now()
	_, err = migrating.ExecContext(t.Context(), "ALTER TABLE app_meta ADD COLUMN extra text")
	require.Error(t, err)
	assert.Less(t, time.Since(start), 5*time.Second)
	var pgErr *pgconn.PgError
	require.ErrorAs(t, err, &pgErr)
	assert.Equal(t, "55P03", pgErr.Code, "lock_not_available")
}

func TestRunUsesTheDefaultLockTimeout(t *testing.T) {
	db, err := migrate.OpenDB(testdb.New(t), migrate.LockTimeout)
	require.NoError(t, err)
	defer func() { _ = db.Close() }()
	var v string
	require.NoError(t, db.QueryRowContext(t.Context(), "SHOW lock_timeout").Scan(&v))
	assert.Equal(t, "5s", v)
}
