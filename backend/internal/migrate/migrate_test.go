package migrate_test

import (
	"bytes"
	"io"
	"log"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/pressly/goose/v3/lock"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/migrate"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// run runs a, which must succeed, and returns what it logged.
func run(t *testing.T, url string, a migrate.Action) *logtest.Recorder {
	t.Helper()
	ctx, rec := logtest.Context(t, t.Context())
	require.NoError(t, migrate.Run(ctx, url, a, io.Discard))
	return rec
}

func TestUpDownUp(t *testing.T) {
	url := testdb.New(t)

	rec := run(t, url, migrate.Up)
	applied := rec.One("migration applied")
	assert.Equal(t, "INFO", applied.Level)
	assert.InDelta(t, 1, applied.Attrs["migration_version"], 0)
	assert.Equal(t, "00001_placeholder.sql", applied.Str("migration_name"))
	assert.Contains(t, applied.Attrs, "duration_ms")
	summary := rec.One("migrations up to date")
	assert.InDelta(t, 1, summary.Attrs["count"], 0)
	assert.InDelta(t, 1, summary.Attrs["db_version"], 0)

	rec = run(t, url, migrate.Up)
	assert.Empty(t, rec.Find("migration applied"))
	assert.InDelta(t, 0, rec.One("migrations up to date").Attrs["count"], 0, "up to date is reported too")

	rec = run(t, url, migrate.Down)
	assert.Equal(t, "00001_placeholder.sql", rec.One("migration rolled back").Str("migration_name"))

	run(t, url, migrate.Up).One("migration applied")
}

func TestDownWithNothingAppliedIsNotAFault(t *testing.T) {
	url := testdb.New(t)
	run(t, url, migrate.Down).One("no migration to roll back")
	run(t, url, migrate.Up)
	run(t, url, migrate.Down)
	run(t, url, migrate.Down).One("no migration to roll back")
}

func TestStatusWritesTheTableAndLogsASummary(t *testing.T) {
	url := testdb.New(t)
	ctx, rec := logtest.Context(t, t.Context())
	var out bytes.Buffer
	require.NoError(t, migrate.Run(ctx, url, migrate.Status, &out))
	assert.Contains(t, out.String(), "00001_placeholder.sql")
	assert.InDelta(t, 1, rec.One("migration status").Attrs["pending"], 0)
}

// goose's own output goes nowhere but slog: made to write its lines, goose
// writes them as JSON through the run's logger, and nothing reaches the
// standard library's log (where goose writes when it has no slog logger).
func TestGooseWritesOnlyThroughSlog(t *testing.T) {
	url := testdb.New(t)
	var std bytes.Buffer
	log.SetOutput(&std)                            //nolint:forbidigo // capturing what goose would write to the standard log
	t.Cleanup(func() { log.SetOutput(os.Stderr) }) //nolint:forbidigo // restoring it
	migrate.VerboseGoose(t)
	rec := run(t, url, migrate.Up)
	var fromGoose int
	for _, l := range rec.Lines() {
		if l.Str("logger") == "goose" {
			fromGoose++
		}
	}
	assert.Positive(t, fromGoose, "goose's lines arrive in the run's logger")
	assert.Empty(t, std.String())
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
			ctx, rec := logtest.Context(t, t.Context())
			err := migrate.Run(ctx, url, migrate.Up, io.Discard)
			mu.Lock()
			defer mu.Unlock()
			outs = append(outs, rec.Text())
			errs = append(errs, err)
		})
	}
	wg.Wait()
	for _, err := range errs {
		require.NoError(t, err)
	}
	applied := 0
	for _, o := range outs {
		applied += strings.Count(o, `"msg":"migration applied"`)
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

	ctx, rec := logtest.Context(t, t.Context())
	done := make(chan error, 1)
	go func() { done <- migrate.Run(ctx, url, migrate.Up, io.Discard) }()

	select {
	case err := <-done:
		t.Fatalf("Run finished while the lock was held: %v", err)
	case <-time.After(1500 * time.Millisecond):
	}
	assert.Equal(t, "WARN", rec.One("waiting for the migration lock held by another run").Level)
	_, err = conn.ExecContext(t.Context(), "SELECT pg_advisory_unlock($1)", lock.DefaultLockID)
	require.NoError(t, err)
	select {
	case err := <-done:
		require.NoError(t, err)
	case <-time.After(15 * time.Second):
		t.Fatal("Run did not finish after the lock was released")
	}
	acquired := rec.Find("migration lock acquired")
	require.NotEmpty(t, acquired)
	assert.Equal(t, "INFO", acquired[0].Level, "a wait is worth an Info line when it ends")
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
