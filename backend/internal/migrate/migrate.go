// Package migrate applies the embedded goose migrations.
package migrate

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"path/filepath"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
	"github.com/pressly/goose/v3/lock"

	"github.com/homeganizr/homeganizr/backend/db"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Action is a migration command.
type Action string

const (
	Up     Action = "up"
	Down   Action = "down" // one step
	Status Action = "status"
)

// LockTimeout is how long a migration statement may wait for a table lock
// (lock_timeout). Without it, an ALTER TABLE queued behind a long transaction
// blocks every other query on the table until it gets its lock. A migration
// that needs longer can raise it with SET LOCAL lock_timeout.
const LockTimeout = 5 * time.Second

// OpenDB opens the database for migrations with lock_timeout set on every
// connection.
func OpenDB(databaseURL string, lockTimeout time.Duration) (*sql.DB, error) {
	cfg, err := pgx.ParseConfig(databaseURL)
	if err != nil {
		return nil, fmt.Errorf("parse database url: %w", err)
	}
	if cfg.RuntimeParams == nil {
		cfg.RuntimeParams = map[string]string{}
	}
	cfg.RuntimeParams["lock_timeout"] = strconv.FormatInt(lockTimeout.Milliseconds(), 10)
	cfg.RuntimeParams["application_name"] = "homeganizr-migrate"
	return stdlib.OpenDB(*cfg), nil
}

// LockWaitWarning is how long a run may wait for the advisory lock before a
// Warn says it is waiting for another run.
const LockWaitWarning = time.Second

// gooseVerbose makes goose write its own lines. Off outside tests.
var gooseVerbose = false

// Keys of the migration lines.
const (
	keyMigrationVersion = "migration_version"
	keyMigrationName    = "migration_name"
	keyDBVersion        = "db_version"
	keyPending          = "pending"
)

// Run executes action against the database at databaseURL. Migrations
// applied and rolled back are logged, one Info line each, then a summary.
// The status table, the output of the status action, is written to out.
// A failure is returned, not logged: the command logs it once.
func Run(ctx context.Context, databaseURL string, action Action, out io.Writer) error {
	log := observability.FromContext(ctx)
	migrations, err := fs.Sub(db.Migrations, "migrations")
	if err != nil {
		return err
	}
	sqlDB, err := OpenDB(databaseURL, LockTimeout)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer func() {
		if err := sqlDB.Close(); err != nil {
			log.LogAttrs(ctx, slog.LevelWarn, "closing the migration database failed", observability.Err(err))
		}
	}()
	if err := sqlDB.PingContext(ctx); err != nil {
		return fmt.Errorf("ping database: %w", err)
	}

	// A PostgreSQL advisory lock serialises concurrent runs (several replicas,
	// or a deploy next to a manual run), so no migration is applied twice.
	locker, err := lock.NewPostgresSessionLocker()
	if err != nil {
		return err
	}
	provider, err := goose.NewProvider(goose.DialectPostgres, sqlDB, migrations,
		goose.WithSessionLocker(loggingLocker{SessionLocker: locker, warnAfter: LockWaitWarning}),
		// goose writes nothing unless verbose (tests only: this package
		// logs each migration itself); anything it does write goes through
		// slog, never to the standard library's log.
		goose.WithVerbose(gooseVerbose),
		goose.WithSlog(log))
	if err != nil {
		return err
	}

	start := time.Now()
	switch action {
	case Up:
		results, err := provider.Up(ctx)
		logResults(ctx, results, err)
		if err != nil {
			return failure(ctx, err)
		}
		version, err := provider.GetDBVersion(ctx)
		if err != nil {
			return fmt.Errorf("read database version: %w", err)
		}
		log.LogAttrs(ctx, slog.LevelInfo, "migrations up to date",
			slog.Int(observability.KeyCount, len(results)), slog.Int64(keyDBVersion, version), observability.DurationMS(time.Since(start)))
	case Down:
		r, err := provider.Down(ctx)
		if errors.Is(err, goose.ErrNoNextVersion) {
			log.LogAttrs(ctx, slog.LevelInfo, "no migration to roll back")
			return nil
		}
		if r != nil {
			logResults(ctx, []*goose.MigrationResult{r}, err)
		}
		if err != nil {
			return failure(ctx, err)
		}
	case Status:
		statuses, err := provider.Status(ctx)
		if err != nil {
			return err
		}
		pending := 0
		for _, s := range statuses {
			if s.State == goose.StatePending {
				pending++
			}
			// The deliberate exception to "everything goes through the
			// logger": the status table is the command's output, for a
			// person, written to the command's stdout (cmd.OutOrStdout).
			if _, err := fmt.Fprintf(out, "%-8s %s\n", s.State, s.Source.Path); err != nil {
				return fmt.Errorf("write status: %w", err)
			}
		}
		log.LogAttrs(ctx, slog.LevelInfo, "migration status",
			slog.Int(observability.KeyCount, len(statuses)), slog.Int(keyPending, pending))
	default:
		return fmt.Errorf("unknown migrate action %q", action)
	}
	return nil
}

// logResults logs each migration that ran, in order. When err is a goose
// PartialError, the migrations applied before the failure are logged too.
func logResults(ctx context.Context, results []*goose.MigrationResult, err error) {
	var partial *goose.PartialError
	if errors.As(err, &partial) {
		results = partial.Applied
	}
	log := observability.FromContext(ctx)
	for _, r := range results {
		if r == nil || r.Error != nil {
			continue
		}
		attrs := []slog.Attr{
			slog.Int64(keyMigrationVersion, r.Source.Version),
			slog.String(keyMigrationName, filepath.Base(r.Source.Path)),
			observability.DurationMS(r.Duration),
		}
		if r.Direction == "down" {
			log.LogAttrs(ctx, slog.LevelInfo, "migration rolled back", attrs...)
		} else {
			log.LogAttrs(ctx, slog.LevelInfo, "migration applied", attrs...)
		}
	}
}

// lockNotAvailable is PostgreSQL's lock_not_available: a statement gave up
// waiting for a table lock after lock_timeout.
const lockNotAvailable = "55P03"

// failure names the migration that failed, and reports at Warn a migration
// that gave up waiting for a table lock. The error itself is returned.
func failure(ctx context.Context, err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == lockNotAvailable {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "migration gave up waiting for a table lock",
			observability.Millis(observability.KeyTimeoutMS, LockTimeout))
	}
	var partial *goose.PartialError
	if errors.As(err, &partial) && partial.Failed != nil && partial.Failed.Source != nil {
		return fmt.Errorf("migration %d (%s): %w", partial.Failed.Source.Version, filepath.Base(partial.Failed.Source.Path), partial.Err)
	}
	return err
}

// loggingLocker is goose's advisory-lock locker, with a Warn when another
// run makes this one wait, and when it gives up.
type loggingLocker struct {
	lock.SessionLocker
	warnAfter time.Duration
}

func (l loggingLocker) SessionLock(ctx context.Context, conn *sql.Conn) error {
	log := observability.FromContext(ctx)
	start := time.Now()
	// The timer's function only writes one line; it runs at most once and
	// cannot outlive the wait it reports on.
	waiting := time.AfterFunc(l.warnAfter, func() {
		log.LogAttrs(ctx, slog.LevelWarn, "waiting for the migration lock held by another run")
	})
	err := l.SessionLocker.SessionLock(ctx, conn)
	waited := !waiting.Stop()
	if err != nil {
		log.LogAttrs(ctx, slog.LevelWarn, "gave up waiting for the migration lock", observability.DurationMS(time.Since(start)))
		return fmt.Errorf("migration lock: %w", err)
	}
	level := slog.LevelDebug
	if waited {
		level = slog.LevelInfo
	}
	log.LogAttrs(ctx, level, "migration lock acquired", observability.DurationMS(time.Since(start)))
	return nil
}
