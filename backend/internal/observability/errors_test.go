package observability_test

import (
	"errors"
	"fmt"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

const contentMarker = "member-written-content"

// A PostgreSQL error carries member content in its message, detail, hint,
// where and internal query (a failed value, a row). The error attribute keeps
// the SQLSTATE, the constraint, table and column, and our own wrapping, and
// never any of that content.
func TestErrNeverLogsPostgresContent(t *testing.T) {
	pgErr := &pgconn.PgError{
		Severity:       "ERROR",
		Code:           "23505",
		Message:        "duplicate key value " + contentMarker,
		Detail:         "Key (title)=(" + contentMarker + ") already exists.",
		Hint:           contentMarker,
		Where:          contentMarker,
		InternalQuery:  contentMarker,
		ConstraintName: "tasks_title_key",
		TableName:      "tasks",
		ColumnName:     "title",
	}
	err := fmt.Errorf("create task: %w", fmt.Errorf("insert: %w", pgErr))

	text := observability.Err(err).Value.String()

	assert.NotContains(t, text, contentMarker)
	assert.NotContains(t, text, "duplicate key value")
	assert.Contains(t, text, "create task: insert: ")
	assert.Contains(t, text, "23505")
	assert.Contains(t, text, "tasks_title_key")
	assert.Contains(t, text, "table tasks")
	assert.Contains(t, text, "column title")
}

// Two PostgreSQL errors joined are both stripped.
func TestErrStripsEveryPostgresErrorInTheTree(t *testing.T) {
	a := &pgconn.PgError{Code: "23505", Message: contentMarker + "-a"}
	b := &pgconn.PgError{Code: "23503", Message: contentMarker + "-b"}
	text := observability.Err(errors.Join(fmt.Errorf("one: %w", a), fmt.Errorf("two: %w", b))).Value.String()
	assert.NotContains(t, text, contentMarker)
	assert.Contains(t, text, "one: ")
	assert.Contains(t, text, "23503")
}

// An error that hides a PostgreSQL error behind its own formatting cannot be
// stripped in place: only the safe description is logged.
func TestErrFallsBackWhenThePostgresTextIsNotFound(t *testing.T) {
	pgErr := &pgconn.PgError{Code: "23505", Message: contentMarker}
	text := observability.Err(opaque{pgErr}).Value.String()
	assert.NotContains(t, text, contentMarker)
	assert.Contains(t, text, "23505")
}

type opaque struct{ err *pgconn.PgError }

func (o opaque) Error() string { return "[" + o.err.Message + "]" }
func (o opaque) Unwrap() error { return o.err }

// A database URL that pgx could not parse is never echoed, whatever it holds:
// pgx's own redaction is best effort and misses shapes it does not know.
func TestErrNeverLogsAnUnparseableDatabaseURL(t *testing.T) {
	_, parsed := pgconn.ParseConfig("postgres://u:" + contentMarker + "@[bad/db")
	unknownShape := &pgconn.ParseConfigError{ConnString: "u " + contentMarker + " h"}
	for _, err := range []error{parsed, unknownShape} {
		text := observability.Err(fmt.Errorf("open database: %w", err)).Value.String()
		assert.NotContains(t, text, contentMarker)
		assert.Contains(t, text, "open database: cannot parse the database url")
	}
}

// A connection error names the host, the database and the user, never the
// password, even where the password would otherwise appear in the text.
func TestErrNeverLogsTheConnectionPassword(t *testing.T) {
	cfg, err := pgconn.ParseConfig("postgres://alice:" + contentMarker + "@127.0.0.1:1/homeganizr?sslmode=disable&connect_timeout=1")
	if !assert.NoError(t, err) {
		return
	}
	cfg.User = "alice-" + contentMarker // the password appears in the text
	_, err = pgconn.ConnectConfig(t.Context(), cfg)
	if !assert.Error(t, err) {
		return
	}
	text := observability.Err(fmt.Errorf("ping database: %w", err)).Value.String()
	assert.NotContains(t, text, contentMarker)
	assert.Contains(t, text, "database=homeganizr")
	assert.Contains(t, text, "127.0.0.1")
}
