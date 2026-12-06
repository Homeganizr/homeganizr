package observability_test

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"strconv"
	"syscall"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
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

// An error type of this module that formats what it wraps its own way is
// logged by its type name, with the PostgreSQL description.
func TestErrOwnTypeThatReformatsItsChild(t *testing.T) {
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
	assert.Equal(t, "ping database: database startup check interrupted after [value hidden] attempts: context canceled", errText(err))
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

// A foreign error whose text merely has the shape of one of our formats is
// not logged as written: what a verb other than %w matched is hidden.
func TestErrHidesWhatAFreeVerbMatched(t *testing.T) {
	assert.Equal(t, "[value hidden] must be positive", errText(errors.New("password="+contentMarker+" must be positive")))

	// A schedule-style error: our own format quoting the rejected input.
	err := fmt.Errorf("%w: %q is not YYYY-MM-DD", schedule.ErrInvalidDate, contentMarker)
	assert.Equal(t, schedule.ErrInvalidDate.Error()+": [value hidden] is not YYYY-MM-DD", errText(err))

	// No exception for numbers: digits a library put in the shape of our
	// date format, or hex from %x, are hidden like any other value.
	digits := errText(fmt.Errorf("%w: %s", errors.New("library sentinel"), "123-45-6789"))
	assert.NotContains(t, digits, "123")
	assert.NotContains(t, digits, "6789")
	date := errText(fmt.Errorf("%w: %04d-%02d-%02d", schedule.ErrInvalidDate, 1984, 2, 31))
	assert.Equal(t, schedule.ErrInvalidDate.Error()+": [value hidden]-[value hidden]-[value hidden]", date)
	observability.WithOwnFormats(t, "%x")
	assert.Equal(t, "[value hidden]", errText(fmt.Errorf("%x", "hunter2")))

	notANumber := fmt.Errorf("ping database: %w after %s attempts: %w", postgres.ErrInterrupted, contentMarker, context.Canceled)
	assert.Equal(t, "ping database: database startup check interrupted after [value hidden] attempts: context canceled", errText(notANumber))
}

// A standard-library wrapper is foreign: its text (here a URL) is hidden,
// what it wraps is still described.
func TestErrHidesAStandardLibraryWrapper(t *testing.T) {
	pgErr := &pgconn.PgError{Code: "23505", Message: contentMarker}
	text := errText(&url.Error{Op: "Get", URL: "https://" + contentMarker, Err: pgErr})
	assert.Equal(t, "*url.Error (detail hidden): postgres error (SQLSTATE 23505)", text)
}

// A network failure outside pgx is readable: operation, network, system
// call and error number. Never the address.
func TestErrDescribesANetworkFailureWithoutItsAddress(t *testing.T) {
	ourWrapping(t)
	err := &net.OpError{Op: "dial", Net: "unix", Addr: &net.UnixAddr{Name: "/run/" + contentMarker, Net: "unix"},
		Err: &os.SyscallError{Syscall: "connect", Err: syscall.ECONNREFUSED}}
	assert.Equal(t, "open database: network dial (unix) failed: system call connect failed: "+syscall.ECONNREFUSED.Error(),
		errText(fmt.Errorf("open database: %w", err)))
}

type nilKids struct{}

func (nilKids) Error() string   { return "x: context canceled" }
func (nilKids) Unwrap() []error { return []error{nil, context.Canceled, nil} }

type selfLoop struct{}

func (selfLoop) Error() string { return "loop" }
func (selfLoop) Unwrap() error { return selfLoop{} }

// A nil wrapped error is skipped, and an Unwrap that returns its own error
// neither hangs nor overflows the stack.
func TestErrSurvivesOddUnwraps(t *testing.T) {
	observability.WithOwnFormats(t, "x: %w")
	assert.Equal(t, "x: context canceled", errText(nilKids{}))
	assert.Equal(t, "detail hidden", errText(selfLoop{}))
}

// Rendering is cheap: the formats are parsed once, nothing is compiled per
// call.
func TestErrAllocatesLittle(t *testing.T) {
	allocs := testing.AllocsPerRun(100, func() { _ = observability.Err(errBenchOwnChain) })
	assert.Less(t, allocs, 500.0, "per-call compilation would cost thousands; the bound leaves room for -race")
}

// A very deep chain is cut at the depth cap, and a huge join is rendered
// once per member: both stay fast.
func TestErrHandlesHugeChains(t *testing.T) {
	deep := error(context.Canceled)
	for range 2000 {
		deep = fmt.Errorf("ping database: %w", deep)
	}
	members := make([]error, 10000)
	for i := range members {
		members[i] = context.Canceled
	}
	start := time.Now()
	assert.Contains(t, errText(deep), "detail hidden")
	assert.Contains(t, errText(errors.Join(members...)), "context canceled")
	assert.Less(t, time.Since(start), 2*time.Second)
}

// A typed nil in a chain, a nil inside a network or system-call error, or an
// error whose text panics never makes logging panic; free-text Op and
// Syscall fields are shown only as short lowercase identifiers.
func TestErrNeverPanicsAndChecksNetworkNames(t *testing.T) {
	ourWrapping(t)
	assert.NotPanics(t, func() {
		assert.Equal(t, "open database: detail hidden", errText(fmt.Errorf("open database: %w", error((*net.OpError)(nil)))))
		assert.Equal(t, "network dial (tcp) failed", errText(&net.OpError{Op: "dial", Net: "tcp"}))
		assert.Equal(t, "system call connect failed", errText(&os.SyscallError{Syscall: "connect"}))
		assert.Equal(t, "detail hidden", errText(panicky{}))
	})
	text := errText(&net.OpError{Op: "dial " + contentMarker, Net: "TCP!", Err: &os.SyscallError{Syscall: contentMarker + " x", Err: syscall.ECONNREFUSED}})
	assert.NotContains(t, text, contentMarker)
	assert.Equal(t, "network [value hidden] ([value hidden]) failed: system call [value hidden] failed: "+syscall.ECONNREFUSED.Error(), text)
}

type panicky struct{}

func (panicky) Error() string { panic("boom") }
