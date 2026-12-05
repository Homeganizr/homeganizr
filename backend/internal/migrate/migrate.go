// Package migrate applies the embedded goose migrations.
package migrate

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
	"github.com/pressly/goose/v3/lock"

	"github.com/homeganizr/homeganizr/backend/db"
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

// Run executes action against the database at databaseURL, writing to out.
func Run(ctx context.Context, databaseURL string, action Action, out io.Writer) error {
	migrations, err := fs.Sub(db.Migrations, "migrations")
	if err != nil {
		return err
	}
	sqlDB, err := OpenDB(databaseURL, LockTimeout)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer func() { _ = sqlDB.Close() }()
	if err := sqlDB.PingContext(ctx); err != nil {
		return fmt.Errorf("ping database: %w", err)
	}

	// A PostgreSQL advisory lock serialises concurrent runs (several replicas,
	// or a deploy next to a manual run), so no migration is applied twice.
	locker, err := lock.NewPostgresSessionLocker()
	if err != nil {
		return err
	}
	provider, err := goose.NewProvider(goose.DialectPostgres, sqlDB, migrations, goose.WithSessionLocker(locker))
	if err != nil {
		return err
	}

	switch action {
	case Up:
		results, err := provider.Up(ctx)
		if err != nil {
			return err
		}
		if len(results) == 0 {
			_, _ = fmt.Fprintln(out, "no migrations to apply")
		}
		for _, r := range results {
			_, _ = fmt.Fprintf(out, "applied %s\n", r.Source.Path)
		}
	case Down:
		r, err := provider.Down(ctx)
		if errors.Is(err, goose.ErrNoNextVersion) {
			_, _ = fmt.Fprintln(out, "no migration to revert")
			return nil
		}
		if err != nil {
			return err
		}
		_, _ = fmt.Fprintf(out, "reverted %s\n", r.Source.Path)
	case Status:
		statuses, err := provider.Status(ctx)
		if err != nil {
			return err
		}
		for _, s := range statuses {
			_, _ = fmt.Fprintf(out, "%-8s %s\n", s.State, s.Source.Path)
		}
	default:
		return fmt.Errorf("unknown migrate action %q", action)
	}
	return nil
}
