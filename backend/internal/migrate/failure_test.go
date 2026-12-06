package migrate

import (
	"errors"
	"fmt"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/pressly/goose/v3"
	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
)

func TestATableLockTimeoutIsAWarnAndTheErrorIsReturned(t *testing.T) {
	ctx, rec := logtest.Context(t, t.Context())
	cause := fmt.Errorf("run migration: %w", &pgconn.PgError{Code: lockNotAvailable, Message: "canceling statement due to lock timeout"})
	err := failure(ctx, cause)
	assert.ErrorIs(t, err, cause)
	line := rec.One("migration gave up waiting for a table lock")
	assert.Equal(t, "WARN", line.Level)
	assert.InDelta(t, LockTimeout.Milliseconds(), line.Attrs["timeout_ms"], 0)
	assert.Empty(t, rec.AtLevel("ERROR"), "the command logs the failure once")
}

func TestAFailedMigrationIsNamedInTheError(t *testing.T) {
	ctx, rec := logtest.Context(t, t.Context())
	cause := errors.New("syntax error")
	err := failure(ctx, &goose.PartialError{
		Failed: &goose.MigrationResult{Source: &goose.Source{Version: 7, Path: "migrations/00007_x.sql"}},
		Err:    cause,
	})
	assert.ErrorIs(t, err, cause)
	assert.EqualError(t, err, "migration 7 (00007_x.sql): syntax error")
	assert.Empty(t, rec.Text())
}

func TestPartiallyAppliedMigrationsAreLogged(t *testing.T) {
	ctx, rec := logtest.Context(t, t.Context())
	applied := &goose.MigrationResult{Source: &goose.Source{Version: 6, Path: "migrations/00006_y.sql"}, Direction: "up"}
	logResults(ctx, nil, &goose.PartialError{Applied: []*goose.MigrationResult{applied}, Err: errors.New("x")})
	assert.Equal(t, "00006_y.sql", rec.One("migration applied").Str(keyMigrationName))
}
