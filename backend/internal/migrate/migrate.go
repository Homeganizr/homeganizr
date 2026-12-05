// Package migrate applies the embedded goose migrations.
package migrate

import (
	"context"
	"database/sql"
	"fmt"
	"io"
	"io/fs"

	"github.com/jackc/pgx/v5/stdlib" // registers the "pgx" database/sql driver
	"github.com/pressly/goose/v3"

	"github.com/homeganizr/homeganizr/backend/db"
)

// Action is a migration command.
type Action string

const (
	Up     Action = "up"
	Down   Action = "down" // one step
	Status Action = "status"
)

// Run executes action against the database at databaseURL, writing to out.
func Run(ctx context.Context, databaseURL string, action Action, out io.Writer) error {
	migrations, err := fs.Sub(db.Migrations, "migrations")
	if err != nil {
		return err
	}
	sqlDB, err := sql.Open("pgx", databaseURL)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer func() { _ = sqlDB.Close() }()
	if err := sqlDB.PingContext(ctx); err != nil {
		return fmt.Errorf("ping database: %w", err)
	}

	provider, err := goose.NewProvider(goose.DialectPostgres, sqlDB, migrations)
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

var _ = stdlib.GetDefaultDriver // keep the driver import explicit
