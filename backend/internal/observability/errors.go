package observability

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"reflect"
	"regexp"
	"strings"
	"sync"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// hidden replaces the text of an error that this module did not write.
const hidden = "detail hidden"

// modulePath prefixes the package path of every type this module defines.
const modulePath = "github.com/homeganizr/homeganizr/backend/"

// safeSentinels are library errors whose fixed text quotes nothing: they are
// logged as they are.
var safeSentinels = []error{
	context.Canceled,
	context.DeadlineExceeded,
	io.EOF,
	io.ErrUnexpectedEOF,
	io.ErrClosedPipe,
	sql.ErrNoRows,
	sql.ErrTxDone,
	sql.ErrConnDone,
	pgx.ErrNoRows,
	pgx.ErrTxClosed,
	pgx.ErrTxCommitRollback,
	net.ErrClosed,
	http.ErrServerClosed,
	http.ErrHandlerTimeout,
	os.ErrDeadlineExceeded,
}

// errorText is the loggable text of err. It is an allowlist, not a cleaner:
// for each layer of the chain it keeps only what this module wrote, and
// never a library's message, which can quote a value, a row or a password.
//
//   - A layer whose text matches one of this module's own error formats
//     (fmt.Errorf and errors.New texts, listed by tools/errgen) keeps that
//     text, with each wrapped error replaced by its own loggable text. A
//     format's verbs other than %w are kept as written: by convention our
//     own formats wrap with %w and quote nothing that came from a person.
//   - errors.Join keeps each joined error's loggable text.
//   - A fixed list of library sentinels (context cancelled, io.EOF, no rows,
//     ...) is logged as is.
//   - A PostgreSQL error is its SQLSTATE, constraint, table and column.
//   - A failed connection is a fixed text with the host, port and database
//     from its configuration, never the driver's message.
//   - A database URL that could not be parsed is a fixed text.
//   - Any other error is "detail hidden" with its Go type when that names
//     something (*strconv.NumError), followed by whatever is loggable in
//     the errors it wraps.
func errorText(err error) string {
	return render(err)
}

func render(err error) string {
	if err == nil {
		return ""
	}
	for _, s := range safeSentinels {
		if err == s { //nolint:errorlint // identity: the sentinel itself, not something wrapping it
			return err.Error()
		}
	}
	switch e := err.(type) { //nolint:errorlint // each layer of the chain is classified on its own
	case *pgconn.PgError:
		return describePgError(e)
	case *pgconn.ConnectError:
		return describeConnectError(e)
	case *pgconn.ParseConfigError:
		return "cannot parse the database url"
	}
	children := unwrap(err)
	if s, ok := renderOwn(err, children); ok {
		return s
	}
	switch typeName(err) {
	case "*errors.joinError":
		parts := make([]string, 0, len(children))
		for _, c := range children {
			parts = append(parts, render(c))
		}
		return strings.Join(parts, "\n")
	case "*errors.errorString", "*fmt.wrapError", "*fmt.wrapErrors":
		// A library's own fmt.Errorf or errors.New: its text is not ours.
		return foreign(hidden, children)
	}
	return foreign(typeName(err)+" ("+hidden+")", children)
}

// foreign is label, followed by the loggable text of the wrapped errors
// that has something to say (a PostgreSQL error several layers down).
func foreign(label string, children []error) string {
	var parts []string
	for _, c := range children {
		if s := render(c); s != hidden {
			parts = append(parts, s)
		}
	}
	if len(parts) == 0 {
		return label
	}
	return label + ": " + strings.Join(parts, "; ")
}

// renderOwn renders err when its text is one this module wrote: it matches
// one of the own formats, with each %w standing for the text of the
// corresponding wrapped error, in order. An error type this module defines
// is its own too; what it wraps is still rendered on its own.
func renderOwn(err error, children []error) (string, bool) {
	text := err.Error()
	for _, f := range ownFormatList() {
		if f.wraps != len(children) {
			continue
		}
		if s, ok := f.render(text, children); ok {
			return s, true
		}
	}
	t := reflect.TypeOf(err)
	for t.Kind() == reflect.Pointer {
		t = t.Elem()
	}
	if !strings.HasPrefix(t.PkgPath(), modulePath) {
		return "", false
	}
	if len(children) == 0 {
		return text, true
	}
	out := text
	for _, c := range children {
		ct := c.Error()
		if ct == "" || !strings.Contains(out, ct) {
			// Our type formats what it wraps its own way: keep its name
			// and render the wrapped errors apart.
			return foreign(typeName(err), children), true
		}
		out = strings.Replace(out, ct, render(c), 1)
	}
	return out, true
}

// unwrap returns the errors err wraps directly, through either Unwrap form.
func unwrap(err error) []error {
	switch u := err.(type) { //nolint:errorlint // one layer of the chain, by hand
	case interface{ Unwrap() []error }:
		return u.Unwrap()
	case interface{ Unwrap() error }:
		if c := u.Unwrap(); c != nil {
			return []error{c}
		}
	}
	return nil
}

func typeName(err error) string { return fmt.Sprintf("%T", err) }

// describePgError is the part of a PostgreSQL error that names the rule it
// broke, never the data that broke it.
func describePgError(e *pgconn.PgError) string {
	var b strings.Builder
	b.WriteString("postgres error (SQLSTATE ")
	b.WriteString(e.Code)
	for _, kv := range [][2]string{{"constraint", e.ConstraintName}, {"table", e.TableName}, {"column", e.ColumnName}} {
		if kv[1] != "" {
			b.WriteString(", " + kv[0] + " " + kv[1])
		}
	}
	b.WriteString(")")
	return b.String()
}

// describeConnectError names where the connection went, from its
// configuration, never the driver's message (which quotes the user and can
// hold what the server answered). A PostgreSQL error it wraps (a refused
// login, a missing database) is added by its code.
func describeConnectError(e *pgconn.ConnectError) string {
	s := "failed to connect to the database"
	if e.Config != nil {
		s += fmt.Sprintf(" (host %s, port %d, database %s)", e.Config.Host, e.Config.Port, e.Config.Database)
	}
	var pgErr *pgconn.PgError
	if errors.As(e.Unwrap(), &pgErr) {
		s += ": " + describePgError(pgErr)
	}
	return s
}

// ownFormat is one of this module's error formats, split around its verbs.
type ownFormat struct {
	literals []string // len(verbs)+1 literal pieces, %% already reduced
	verbs    []string // each verb, "w" for %w
	wraps    int      // how many %w
}

var verbRe = regexp.MustCompile(`%[-+# 0]*(\[\d+\])?(\d+|\*)?(\.(\d+|\*)?)?[a-zA-Z%]`)

var ownFormatList = onceFormats()

func onceFormats() func() []ownFormat {
	return sync.OnceValue(func() []ownFormat {
		out := make([]ownFormat, 0, len(ownFormats))
		for _, s := range ownFormats {
			out = append(out, parseFormat(s))
		}
		return out
	})
}

func parseFormat(s string) ownFormat {
	var f ownFormat
	lit := ""
	last := 0
	for _, m := range verbRe.FindAllStringIndex(s, -1) {
		v := s[m[0]:m[1]]
		lit += s[last:m[0]]
		last = m[1]
		if v == "%%" {
			lit += "%"
			continue
		}
		f.literals = append(f.literals, lit)
		lit = ""
		verb := v[len(v)-1:]
		f.verbs = append(f.verbs, verb)
		if verb == "w" {
			f.wraps++
		}
	}
	f.literals = append(f.literals, lit+s[last:])
	return f
}

// render matches text against f, the i-th %w standing for children[i]'s
// text exactly and any other verb for any text, and returns f with each %w
// replaced by that child's loggable text.
func (f ownFormat) render(text string, children []error) (string, bool) {
	var re strings.Builder
	re.WriteString(`(?s)^`)
	w := 0
	for i, v := range f.verbs {
		re.WriteString(regexp.QuoteMeta(f.literals[i]))
		if v == "w" {
			re.WriteString("(" + regexp.QuoteMeta(children[w].Error()) + ")")
			w++
		} else {
			re.WriteString("(.*?)")
		}
	}
	re.WriteString(regexp.QuoteMeta(f.literals[len(f.literals)-1]) + "$")
	rx, err := regexp.Compile(re.String())
	if err != nil {
		return "", false
	}
	m := rx.FindStringSubmatch(text)
	if m == nil {
		return "", false
	}
	var b strings.Builder
	w = 0
	for i, v := range f.verbs {
		b.WriteString(f.literals[i])
		if v == "w" {
			b.WriteString(render(children[w]))
			w++
		} else {
			b.WriteString(m[i+1])
		}
	}
	b.WriteString(f.literals[len(f.literals)-1])
	return b.String(), true
}
