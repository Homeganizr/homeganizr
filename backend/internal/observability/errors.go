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
	"slices"
	"strings"
	"sync"
	"syscall"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// hidden replaces the text of an error that this module did not write.
const hidden = "detail hidden"

// valueHidden replaces whatever a verb other than %w put into one of our own
// error texts (or an Op, Net or Syscall field that is not an identifier).
const valueHidden = "[value hidden]"

// maxDepth caps how deep a chain is rendered; deeper layers are hidden. It
// also stops an Unwrap that returns its own error.
const maxDepth = 32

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
//     (fmt.Errorf and errors.New texts, listed by tools/errgen) is logged as
//     that format, each %w replaced by the wrapped error's loggable text.
//     What any other verb put there is replaced by "[value hidden]",
//     numbers included: the shape of a format is not proof that the value
//     in it is ours to show.
//   - errors.Join keeps each joined error's loggable text.
//   - A fixed list of library sentinels (context cancelled, io.EOF, no rows,
//     ...) and system error numbers (connection refused) are logged as is.
//   - A network operation (*net.OpError) is its operation and network, then
//     what it wraps; a system call (*os.SyscallError) its name, then what it
//     wraps. Each name only when a short lowercase identifier. Never an
//     address.
//   - A typed nil is hidden, and an error whose text panics is hidden.
//   - A PostgreSQL error is its SQLSTATE, constraint, table and column.
//   - A failed connection is a fixed text with the host, port and database
//     from its configuration, never the driver's message.
//   - A database URL that could not be parsed is a fixed text.
//   - Any other error is "detail hidden" with its Go type when that names
//     something (*strconv.NumError), followed by whatever is loggable in
//     the errors it wraps.
//
// Error types this module defines are trusted by type: their own text is
// logged when they wrap nothing.
func errorText(err error) (text string) {
	defer func() {
		// Logging an error must never take a request or start-up down: an
		// error whose text panics is hidden.
		if recover() != nil {
			text = hidden
		}
	}()
	return render(err, 0)
}

// identRe is what an Op, Net or Syscall field must look like to be shown:
// the standard library only puts short constants there.
var identRe = regexp.MustCompile(`^[a-z0-9_-]{1,32}$`)

// ident is s when it is a short lowercase identifier, else valueHidden.
func ident(s string) string {
	if identRe.MatchString(s) {
		return s
	}
	return valueHidden
}

// isNilPointer reports whether err is a typed nil (a nil pointer in an
// error interface), whose methods may panic.
func isNilPointer(err error) bool {
	v := reflect.ValueOf(err)
	return v.Kind() == reflect.Pointer && v.IsNil()
}

func render(err error, depth int) string {
	if err == nil {
		return ""
	}
	if depth >= maxDepth || isNilPointer(err) {
		return hidden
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
	case syscall.Errno:
		return e.Error()
	case *net.OpError:
		return "network " + ident(e.Op) + " (" + ident(e.Net) + ") failed" + suffix(render(e.Err, depth+1))
	case *os.SyscallError:
		return "system call " + ident(e.Syscall) + " failed" + suffix(render(e.Err, depth+1))
	}
	children := unwrap(err)
	if s, ok := renderOwn(err, children, depth); ok {
		return s
	}
	switch typeName(err) {
	case "*errors.joinError":
		parts := make([]string, 0, len(children))
		for _, c := range children {
			parts = append(parts, render(c, depth+1))
		}
		return strings.Join(parts, "\n")
	case "*errors.errorString", "*fmt.wrapError", "*fmt.wrapErrors":
		// A library's own fmt.Errorf or errors.New: its text is not ours.
		return foreign(hidden, children, depth)
	}
	return foreign(typeName(err)+" ("+hidden+")", children, depth)
}

// suffix is ": "+s, or "" when s says nothing.
func suffix(s string) string {
	if s == "" || s == hidden {
		return ""
	}
	return ": " + s
}

// foreign is label, followed by the loggable text of the wrapped errors
// that has something to say (a PostgreSQL error several layers down).
func foreign(label string, children []error, depth int) string {
	var parts []string
	for _, c := range children {
		if s := render(c, depth+1); s != hidden {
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
func renderOwn(err error, children []error, depth int) (string, bool) {
	var text string
	var childTexts []string
	for _, f := range ownFormatsByWraps()[len(children)] {
		if text == "" {
			text = err.Error()
			childTexts = make([]string, len(children))
			for i, c := range children {
				childTexts[i] = c.Error()
			}
		}
		if f.match(text, childTexts) {
			return f.render(children, depth), true
		}
	}
	t := reflect.TypeOf(err)
	for t.Kind() == reflect.Pointer {
		t = t.Elem()
	}
	if !strings.HasPrefix(t.PkgPath(), modulePath) {
		return "", false
	}
	if text == "" {
		text = err.Error()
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
			return foreign(typeName(err), children, depth), true
		}
		out = strings.Replace(out, ct, render(c, depth+1), 1)
	}
	return out, true
}

// unwrap returns the non-nil errors err wraps directly, through either
// Unwrap form.
func unwrap(err error) []error {
	var out []error
	switch u := err.(type) { //nolint:errorlint // one layer of the chain, by hand
	case interface{ Unwrap() []error }:
		for _, c := range u.Unwrap() {
			if c != nil {
				out = append(out, c)
			}
		}
	case interface{ Unwrap() error }:
		if c := u.Unwrap(); c != nil {
			out = []error{c}
		}
	}
	return out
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

// ownFormat is one of this module's error formats, split around its verbs,
// parsed once.
type ownFormat struct {
	literals []string // len(verbs)+1 literal pieces, %% already reduced
	verbs    []byte   // each verb's letter, 'w' for %w
	wraps    int      // how many %w
}

var verbRe = regexp.MustCompile(`%[-+# 0]*(\[\d+\])?(\d+|\*)?(\.(\d+|\*)?)?[a-zA-Z%]`)

var ownFormatsByWraps = onceFormats()

// onceFormats parses ownFormats once, grouped by their number of %w, the
// most specific first (the most literal text), so that a text matching two
// formats is rendered by the one that fixes more of it.
func onceFormats() func() map[int][]ownFormat {
	return sync.OnceValue(func() map[int][]ownFormat {
		out := map[int][]ownFormat{}
		for _, s := range ownFormats {
			f := parseFormat(s)
			out[f.wraps] = append(out[f.wraps], f)
		}
		for _, fs := range out {
			slices.SortStableFunc(fs, func(a, b ownFormat) int { return b.literalLen() - a.literalLen() })
		}
		return out
	})
}

func (f ownFormat) literalLen() int {
	n := 0
	for _, l := range f.literals {
		n += len(l)
	}
	return n
}

func parseFormat(s string) ownFormat {
	var f ownFormat
	var lit strings.Builder
	last := 0
	for _, m := range verbRe.FindAllStringIndex(s, -1) {
		v := s[m[0]:m[1]]
		lit.WriteString(s[last:m[0]])
		last = m[1]
		if v == "%%" {
			lit.WriteByte('%')
			continue
		}
		f.literals = append(f.literals, lit.String())
		lit.Reset()
		verb := v[len(v)-1]
		f.verbs = append(f.verbs, verb)
		if verb == 'w' {
			f.wraps++
		}
	}
	lit.WriteString(s[last:])
	f.literals = append(f.literals, lit.String())
	return f
}

// match matches text against f: literals and each %w (standing for the
// child's text) must appear exactly, in order; any other verb matches any
// text. With free verbs matching
// anything, matching each fixed run at its leftmost place is enough (glob
// matching), so this is linear in the text.
func (f ownFormat) match(text string, childTexts []string) bool {
	// Cheap rejection first: the first literal starts the text and the last
	// one ends it, whatever the verbs.
	if !strings.HasPrefix(text, f.literals[0]) || !strings.HasSuffix(text, f.literals[len(f.literals)-1]) {
		return false
	}
	// The format as alternating fixed runs and free verbs: fixed[k] comes
	// before free slot k.
	var fixed []string
	slots := 0
	var run strings.Builder
	w := 0
	for i, v := range f.verbs {
		run.WriteString(f.literals[i])
		if v == 'w' {
			run.WriteString(childTexts[w])
			w++
			continue
		}
		fixed = append(fixed, run.String())
		slots++
		run.Reset()
	}
	run.WriteString(f.literals[len(f.literals)-1])
	fixed = append(fixed, run.String())

	if slots == 0 {
		return text == fixed[0]
	}
	if !strings.HasPrefix(text, fixed[0]) {
		return false
	}
	last := fixed[len(fixed)-1]
	if len(text)-len(last) < len(fixed[0]) || !strings.HasSuffix(text, last) {
		return false
	}
	pos, end := len(fixed[0]), len(text)-len(last)
	for k := range slots - 1 {
		seg := fixed[k+1]
		at := strings.Index(text[pos:end], seg)
		if at < 0 {
			return false
		}
		pos += at + len(seg)
	}
	return true
}

// render is f with each %w replaced by the child's loggable text and every
// other verb by valueHidden, whatever the verb: the shape of a format is not
// proof that the value in it is ours to show, numbers included.
func (f ownFormat) render(children []error, depth int) string {
	var b strings.Builder
	w := 0
	for i, v := range f.verbs {
		b.WriteString(f.literals[i])
		if v == 'w' {
			b.WriteString(render(children[w], depth+1))
			w++
		} else {
			b.WriteString(valueHidden)
		}
	}
	b.WriteString(f.literals[len(f.literals)-1])
	return b.String()
}
