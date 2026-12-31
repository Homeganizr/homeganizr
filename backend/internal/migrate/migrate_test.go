package migrate_test

import (
	"bytes"
	"io"
	"log"
	neturl "net/url"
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

// migrations are the embedded migrations, in order.
var migrations = []string{"00001_schema.sql", "00002_task_items.sql", "00003_task_places.sql", "00004_task_steps.sql", "00005_email_changes.sql", "00006_demo.sql", "00007_two_step.sql", "00008_erase_removed_members.sql", "00009_oauth.sql"}

// cfg is the run configuration for the database at url, granting the
// application role of the test environment.
func cfg(url string) migrate.Config {
	return migrate.Config{DatabaseURL: url, AppRole: testdb.AppRole()}
}

// run runs a, which must succeed, and returns what it logged.
func run(t *testing.T, url string, a migrate.Action) *logtest.Recorder {
	t.Helper()
	ctx, rec := logtest.Context(t, t.Context())
	require.NoError(t, migrate.Run(ctx, cfg(url), a, io.Discard))
	return rec
}

// Applying the migrations logs each of them, and doing it again does nothing.
func TestUpAppliesEveryMigrationOnce(t *testing.T) {
	url := testdb.New(t)
	testdb.AppURL(t, url) // the application role must exist

	rec := run(t, url, migrate.Up)
	applied := rec.Find("migration applied")
	require.Len(t, applied, len(migrations))
	for i, line := range applied {
		assert.Equal(t, "INFO", line.Level)
		assert.Equal(t, migrations[i], line.Str("migration_name"))
		assert.Contains(t, line.Attrs, "duration_ms")
	}
	summary := rec.One("migrations up to date")
	assert.InDelta(t, len(migrations), summary.Attrs["count"], 0)
	assert.InDelta(t, len(migrations), summary.Attrs["db_version"], 0)

	rec = run(t, url, migrate.Up)
	assert.Empty(t, rec.Find("migration applied"))
	assert.InDelta(t, 0, rec.One("migrations up to date").Attrs["count"], 0, "up to date is reported too")
}

func TestDownWithNothingAppliedIsNotAFault(t *testing.T) {
	url := testdb.New(t)
	testdb.AppURL(t, url)
	run(t, url, migrate.Down).One("no migration to roll back")
	run(t, url, migrate.Up)
	for range migrations {
		run(t, url, migrate.Down)
	}
	run(t, url, migrate.Down).One("no migration to roll back")
}

func TestStatusWritesTheTableAndLogsASummary(t *testing.T) {
	url := testdb.New(t)
	ctx, rec := logtest.Context(t, t.Context())
	var out bytes.Buffer
	require.NoError(t, migrate.Run(ctx, cfg(url), migrate.Status, &out))
	for _, m := range migrations {
		assert.Contains(t, out.String(), m)
	}
	assert.InDelta(t, len(migrations), rec.One("migration status").Attrs["pending"], 0)
}

// Migrations never create the application role. Up stops before migrating,
// with an error that says what to do, when the role does not exist; nothing
// is applied.
func TestUpStopsWhenTheApplicationRoleIsMissing(t *testing.T) {
	url := testdb.New(t)
	ctx, rec := logtest.Context(t, t.Context())
	err := migrate.Run(ctx, migrate.Config{DatabaseURL: url, AppRole: "homeganizr_no_such_role"}, migrate.Up, io.Discard)
	require.ErrorIs(t, err, migrate.ErrAppRoleMissing)
	assert.Contains(t, err.Error(), "create it before migrating")
	assert.Empty(t, rec.Find("migration applied"))

	var out bytes.Buffer
	require.NoError(t, migrate.Run(ctx, cfg(url), migrate.Status, &out))
	assert.InDelta(t, len(migrations), rec.One("migration status").Attrs["pending"], 0, "nothing was applied")
}

// The rights of the role that runs the migrations are not the application's:
// it is refused as the application role.
func TestTheMigrationsRefuseTheMigrationRoleAsTheApplicationRole(t *testing.T) {
	url := testdb.New(t)
	u, err := neturl.Parse(url)
	require.NoError(t, err)
	ctx, _ := logtest.Context(t, t.Context())
	err = migrate.Run(ctx, migrate.Config{DatabaseURL: url, AppRole: u.User.Username()}, migrate.Up, io.Discard)
	var pgErr *pgconn.PgError
	require.ErrorAs(t, err, &pgErr)
	assert.Equal(t, "0LP01", pgErr.Code, "invalid_grant_operation")
}

func TestUpStopsOnADatabaseThatIsNotInUTF8(t *testing.T) {
	url := testdb.NewEncoded(t, "SQL_ASCII")
	testdb.AppURL(t, url)
	ctx, rec := logtest.Context(t, t.Context())
	require.ErrorIs(t, migrate.Run(ctx, cfg(url), migrate.Up, io.Discard), migrate.ErrNotUTF8)
	assert.Empty(t, rec.Find("migration applied"))
}

// A database that records a migration this program does not have is refused by
// every action, with an error that says what to do, and is left as it is.
func TestEveryActionRefusesADatabaseNewerThanTheProgram(t *testing.T) {
	url := testdb.New(t)
	testdb.AppURL(t, url)
	run(t, url, migrate.Up)
	db, err := migrate.OpenDB(url, migrate.LockTimeout)
	require.NoError(t, err)
	defer func() { _ = db.Close() }()
	_, err = db.ExecContext(t.Context(), `INSERT INTO goose_db_version (version_id, is_applied) VALUES ($1, true)`, len(migrations)+1)
	require.NoError(t, err)

	for _, action := range []migrate.Action{migrate.Up, migrate.Down, migrate.DownAll, migrate.CheckEmpty, migrate.Status} {
		t.Run(string(action), func(t *testing.T) {
			ctx, rec := logtest.Context(t, t.Context())
			err := migrate.Run(ctx, cfg(url), action, io.Discard)
			require.ErrorIs(t, err, migrate.ErrNewerDatabase)
			assert.Contains(t, err.Error(), "create it again and migrate")
			assert.InDelta(t, len(migrations)+1, rec.One("the database is newer than this program").Attrs["db_version"], 0)
			var households int
			require.NoError(t, db.QueryRowContext(t.Context(), `SELECT count(*) FROM household`).Scan(&households), "the schema is still there")
		})
	}
}

// goose's own output goes nowhere but slog: made to write its lines, goose
// writes them as JSON through the run's logger, and nothing reaches the
// standard library's log (where goose writes when it has no slog logger).
func TestGooseWritesOnlyThroughSlog(t *testing.T) {
	url := testdb.New(t)
	testdb.AppURL(t, url)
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
	testdb.AppURL(t, url)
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
			err := migrate.Run(ctx, cfg(url), migrate.Up, io.Discard)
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
	assert.Equal(t, len(migrations), applied, "each migration is applied by exactly one runner: %v", outs)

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
	testdb.AppURL(t, url)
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
	go func() { done <- migrate.Run(ctx, cfg(url), migrate.Up, io.Discard) }()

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
	testdb.AppURL(t, url)
	run(t, url, migrate.Up)

	// Another session holds a lock on the table.
	holder, err := migrate.OpenDB(url, time.Minute)
	require.NoError(t, err)
	defer func() { _ = holder.Close() }()
	tx, err := holder.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), "LOCK TABLE household IN ACCESS EXCLUSIVE MODE")
	require.NoError(t, err)

	migrating, err := migrate.OpenDB(url, 300*time.Millisecond)
	require.NoError(t, err)
	defer func() { _ = migrating.Close() }()
	start := time.Now()
	_, err = migrating.ExecContext(t.Context(), "ALTER TABLE household ADD COLUMN extra text")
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

// Every migration is reverted by one action, however many there are, and the
// check that follows passes only when nothing is left: version zero, no object
// and no right of the application role in schema public. The database migrates
// up again after a full revert.
func TestDownAllLeavesAnEmptyDatabase(t *testing.T) {
	url := testdb.New(t)
	testdb.AppURL(t, url)
	run(t, url, migrate.Up)

	ctx, rec := logtest.Context(t, t.Context())
	require.ErrorIs(t, migrate.Run(ctx, cfg(url), migrate.CheckEmpty, io.Discard), migrate.ErrNotEmpty)
	assert.InDelta(t, len(migrations), rec.One("database not empty after the full revert").Attrs["db_version"], 0)
	var left []string
	for _, line := range rec.Find("object left behind") {
		left = append(left, line.Str("object"))
	}
	assert.Contains(t, left, "table public.household")
	assert.Contains(t, left, "function public.require_live_member")

	rec = run(t, url, migrate.DownAll)
	assert.Len(t, rec.Find("migrations rolled back"), 1)
	run(t, url, migrate.CheckEmpty).One("database is empty: version zero, no object left")
	db, err := migrate.OpenDB(url, migrate.LockTimeout)
	require.NoError(t, err)
	defer func() { _ = db.Close() }()
	var grants int
	require.NoError(t, db.QueryRowContext(t.Context(), `
		SELECT count(*) FROM pg_namespace n CROSS JOIN LATERAL aclexplode(n.nspacl) a
		JOIN pg_roles r ON r.oid = a.grantee
		WHERE n.nspname = 'public' AND r.rolname = $1`, testdb.AppRole()).Scan(&grants))
	assert.Zero(t, grants)

	// Nothing applied: a second full revert is not a fault.
	run(t, url, migrate.DownAll)

	assert.Len(t, run(t, url, migrate.Up).Find("migration applied"), len(migrations))
}

// A migration that leaves an object behind, a type here, fails the check
// although the recorded version is zero.
func TestCheckEmptyFindsAnObjectLeftBehind(t *testing.T) {
	url := testdb.New(t)
	testdb.AppURL(t, url)
	run(t, url, migrate.Up)
	run(t, url, migrate.DownAll)

	db, err := migrate.OpenDB(url, migrate.LockTimeout)
	require.NoError(t, err)
	defer func() { _ = db.Close() }()
	_, err = db.ExecContext(t.Context(), `CREATE TYPE public.left_behind AS ENUM ('a')`)
	require.NoError(t, err)

	ctx, rec := logtest.Context(t, t.Context())
	require.ErrorIs(t, migrate.Run(ctx, cfg(url), migrate.CheckEmpty, io.Discard), migrate.ErrNotEmpty)
	assert.Equal(t, "enum type public.left_behind", rec.One("object left behind").Str("object"))
}
