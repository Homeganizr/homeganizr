package observability_test

import (
	"context"
	"errors"
	"fmt"
	"strconv"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/postgres"
)

const contentMarker = "member-written-content"

func errText(err error) string { return observability.Err(err).Value.String() }

// ourWrapping registers the wrapping texts these tests use as if our own
// code wrote them (tools/errgen lists only what non-test code writes).
func ourWrapping(t *testing.T) {
	t.Helper()
	observability.WithOwnFormats(t, "create task: %w", "insert: %w", "one: %w", "two: %w", "parse due date: %w", "read limit: %w", "open database: %w")
}

// A PostgreSQL error carries member content in its message, detail, hint,
// where and internal query (a failed value, a row). The error attribute keeps
// the SQLSTATE, the constraint, table and column, and our own wrapping, and
// never any of that content.
func TestErrNeverLogsPostgresContent(t *testing.T) {
	ourWrapping(t)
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
	text := errText(fmt.Errorf("create task: %w", fmt.Errorf("insert: %w", pgErr)))

	assert.Equal(t, "create task: insert: postgres error (SQLSTATE 23505, constraint tasks_title_key, table tasks, column title)", text)
}

// Two PostgreSQL errors joined are both described, each with our wrapping.
func TestErrDescribesEveryPostgresErrorInTheTree(t *testing.T) {
	ourWrapping(t)
	a := &pgconn.PgError{Code: "23505", Message: contentMarker + "-a"}
	b := &pgconn.PgError{Code: "23503", Message: contentMarker + "-b"}
	text := errText(errors.Join(fmt.Errorf("one: %w", a), fmt.Errorf("two: %w", b)))
	assert.Equal(t, "one: postgres error (SQLSTATE 23505)\ntwo: postgres error (SQLSTATE 23503)", text)
}

// An error type that hides a PostgreSQL error behind its own formatting is
// not trusted: only its type and the PostgreSQL description are logged.
func TestErrHidesAForeignWrapper(t *testing.T) {
	pgErr := &pgconn.PgError{Code: "23505", Message: contentMarker}
	text := errText(opaque{pgErr})
	assert.NotContains(t, text, contentMarker)
	assert.Contains(t, text, "23505")
}

type opaque struct{ err *pgconn.PgError }

func (o opaque) Error() string { return "[" + o.err.Message + "]" }
func (o opaque) Unwrap() error { return o.err }

// pgx's own errors quote the value they could not encode; standard parse
// errors quote their input. None of it is logged; our wrapping is.
func TestErrNeverLogsALibraryMessage(t *testing.T) {
	ourWrapping(t)
	_, encErr := pgtype.NewMap().Encode(pgtype.Int4OID, pgtype.BinaryFormatCode, contentMarker, nil)
	require.Error(t, encErr)
	require.Contains(t, encErr.Error(), contentMarker, "the library error does quote the value")
	_, numErr := strconv.Atoi(contentMarker)
	_, timeErr := time.Parse(time.DateOnly, contentMarker)
	libErr := errors.New("library says " + contentMarker)

	for _, tc := range []struct {
		err  error
		want string
	}{
		{fmt.Errorf("create task: %w", fmt.Errorf("failed to encode args[0]: %w", encErr)), "create task: detail hidden"},
		{fmt.Errorf("read limit: %w", numErr), "read limit: *strconv.NumError (detail hidden)"},
		{fmt.Errorf("parse due date: %w", timeErr), "parse due date: *time.ParseError (detail hidden)"},
		{fmt.Errorf("create task: %w", libErr), "create task: detail hidden"},
		{libErr, "detail hidden"},
	} {
		text := errText(tc.err)
		assert.NotContains(t, text, contentMarker)
		assert.Equal(t, tc.want, text)
	}
}

// Our own leaf texts and the standard sentinels are logged as written,
// through single and multiple %w.
func TestErrKeepsOurOwnTextAndSafeSentinels(t *testing.T) {
	err := fmt.Errorf("ping database: %w after %d attempts: %w", postgres.ErrInterrupted, 3, context.Canceled)
	assert.Equal(t, "ping database: database startup check interrupted after 3 attempts: context canceled", errText(err))
	assert.Equal(t, "ping database: context deadline exceeded", errText(fmt.Errorf("ping database: %w", context.DeadlineExceeded)))
}

// A database URL that pgx could not parse is never echoed, whatever it holds:
// pgx's own redaction is best effort and misses shapes it does not know.
func TestErrNeverLogsAnUnparseableDatabaseURL(t *testing.T) {
	ourWrapping(t)
	_, parsed := pgconn.ParseConfig("postgres://u:" + contentMarker + "@[bad/db")
	unknownShape := &pgconn.ParseConfigError{ConnString: "u " + contentMarker + " h"}
	for _, err := range []error{parsed, unknownShape} {
		assert.Equal(t, "open database: cannot parse the database url", errText(fmt.Errorf("open database: %w", err)))
	}
}

// A connection error names the host, the port and the database, from the
// configuration. Nothing is replaced in place, so a short password, or one
// equal to the user or database name, leaves no trace: the line is the same
// whatever the password.
func TestErrNeverHintsAtTheConnectionPassword(t *testing.T) {
	var texts []string
	for _, password := range []string{"o", "homeganizr", contentMarker} {
		cfg, err := pgconn.ParseConfig("postgres://homeganizr:" + password + "@127.0.0.1:1/homeganizr?sslmode=disable&connect_timeout=1")
		require.NoError(t, err)
		_, err = pgconn.ConnectConfig(t.Context(), cfg)
		require.Error(t, err)
		text := errText(fmt.Errorf("ping database: %w", err))
		assert.NotContains(t, text, "redacted")
		assert.NotContains(t, text, contentMarker)
		texts = append(texts, text)
	}
	assert.Equal(t, "ping database: failed to connect to the database (host 127.0.0.1, port 1, database homeganizr)", texts[0])
	assert.Equal(t, texts[0], texts[1])
	assert.Equal(t, texts[0], texts[2])
}
