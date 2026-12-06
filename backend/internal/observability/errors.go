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
	"slices"
	"regexp"
	"strings"
	"sync"
	"syscall"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// hidden replaces the text of an error that this module did not write.
const hidden = "detail hidden"

// valueHidden replaces what a verb other than %w put into one of our own
// error texts, unless it is a plain number for a numeric verb.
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
//     What any other verb put there is replaced by "[value hidden]", except
//     a plain number for a numeric verb (%d, ...): the shape of a format is
//     not proof that the value in it is ours to show.
//   - errors.Join keeps each joined error's loggable text.
//   - A fixed list of library sentinels (context cancelled, io.EOF, no rows,
//     ...) and system error numbers (connection refused) are logged as is.
//   - A network operation (*net.OpError) is its operation and network, then
//     what it wraps; a system call (*os.SyscallError) its name, then what it
//     wraps. Never an address.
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
func errorText(err error) string {
	return render(err, 0)
}

func render(err error, depth int) string {
	if err == nil {
		return ""
	}
	if depth >= maxDepth {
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
		return "network " + e.Op + " (" + e.Net + ") failed" + suffix(render(e.Err, depth+1))
	case *os.SyscallError:
		return "system call " + e.Syscall + " failed" + suffix(render(e.Err, depth+1))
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
		if captures, ok := f.match(text, childTexts); ok {
			return f.render(captures, children, depth), true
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
// text. It returns what each verb matched. With free verbs matching
// anything, matching each fixed run at its leftmost place is enough (glob
// matching), so this is linear in the text.
func (f ownFormat) match(text string, childTexts []string) ([]string, bool) {
	// Cheap rejection first: the first literal starts the text and the last
	// one ends it, whatever the verbs.
	if !strings.HasPrefix(text, f.literals[0]) || !strings.HasSuffix(text, f.literals[len(f.literals)-1]) {
		return nil, false
	}
	// The format as alternating fixed runs and free verbs: fixed[k] comes
	// before free slot k; slotVerb[k] is the verb index of that slot (-1 for
	// the end).
	var fixed []string
	var slotVerb []int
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
		slotVerb = append(slotVerb, i)
		run.Reset()
	}
	run.WriteString(f.literals[len(f.literals)-1])
	fixed = append(fixed, run.String())

	captures := make([]string, len(f.verbs))
	if len(slotVerb) == 0 {
		return captures, text == fixed[0]
	}
	if !strings.HasPrefix(text, fixed[0]) {
		return nil, false
	}
	last := fixed[len(fixed)-1]
	if len(text)-len(last) < len(fixed[0]) || !strings.HasSuffix(text, last) {
		return nil, false
	}
	pos, end := len(fixed[0]), len(text)-len(last)
	for k, vi := range slotVerb {
		if k == len(slotVerb)-1 {
			captures[vi] = text[pos:end]
			break
		}
		seg := fixed[k+1]
		at := strings.Index(text[pos:end], seg)
		if at < 0 {
			return nil, false
		}
		captures[vi] = text[pos : pos+at]
		pos += at + len(seg)
	}
	return captures, true
}

// render is f with each %w replaced by the child's loggable text and each
// other verb by valueHidden, or by its capture when the verb is numeric and
// the capture a plain number.
func (f ownFormat) render(captures []string, children []error, depth int) string {
	var b strings.Builder
	w := 0
	for i, v := range f.verbs {
		b.WriteString(f.literals[i])
		switch {
		case v == 'w':
			b.WriteString(render(children[w], depth+1))
			w++
		case isNumber(v, captures[i]):
			b.WriteString(captures[i])
		default:
			b.WriteString(valueHidden)
		}
	}
	b.WriteString(f.literals[len(f.literals)-1])
	return b.String()
}

// isNumber reports whether s is what numeric verb v prints for a number: an
// optionally signed run of decimal digits for %d, of binary, octal or hex
// digits for %b, %o, %x and %X (with an optional base prefix).
func isNumber(v byte, s string) bool {
	digits := map[byte]string{'d': "0123456789", 'b': "01", 'o': "01234567", 'x': "0123456789abcdef", 'X': "0123456789ABCDEF"}[v]
	if digits == "" {
		return false
	}
	s = strings.TrimLeft(s, "+-")
	for _, p := range []string{"0x", "0X", "0b", "0o"} {
		s = strings.TrimPrefix(s, p)
	}
	if s == "" {
		return false
	}
	for _, r := range s {
		if !strings.ContainsRune(digits, r) {
			return false
		}
	}
	return true
}
