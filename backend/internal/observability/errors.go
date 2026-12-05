package observability

import (
	"fmt"
	"strings"

	"github.com/jackc/pgx/v5/pgconn"
)

// Fixed texts that replace error text which may carry content or secrets.
const (
	unparseableURL = "cannot parse the database url"
	redacted       = "[redacted]"
)

// errorText is the loggable text of err: its whole wrapped chain, except
// what may carry member content or a secret.
//
//   - A PostgreSQL error (*pgconn.PgError) is replaced by its SQLSTATE,
//     constraint, table and column. Its message, detail, hint, where and
//     internal query can quote the values of a row: they are never logged.
//   - A database URL that could not be parsed (*pgconn.ParseConfigError) is
//     replaced by a fixed text: pgx hides the password on a best-effort basis
//     only.
//   - The password of a failed connection (*pgconn.ConnectError) is replaced
//     wherever it appears. The host, database and user stay.
//
// When an error's text cannot be found in the chain's text (an error that
// formats what it wraps its own way), only the safe descriptions are kept.
func errorText(err error) string {
	text := err.Error()
	var safe []string
	clean := true
	walk(err, func(e error) {
		switch e := e.(type) {
		case *pgconn.PgError:
			s := describePgError(e)
			safe = append(safe, s)
			clean = replace(&text, e.Error(), s) && clean
		case *pgconn.ParseConfigError:
			safe = append(safe, unparseableURL)
			clean = replace(&text, e.Error(), unparseableURL) && clean
		case *pgconn.ConnectError:
			if e.Config != nil && e.Config.Password != "" {
				text = strings.ReplaceAll(text, e.Config.Password, redacted)
			}
		}
	})
	if !clean {
		return strings.Join(safe, "; ")
	}
	return text
}

// replace replaces every old in *text with s, and reports whether old was
// found. An empty old is not found.
func replace(text *string, old, s string) bool {
	if old == "" || !strings.Contains(*text, old) {
		return false
	}
	*text = strings.ReplaceAll(*text, old, s)
	return true
}

// describePgError is the part of a PostgreSQL error that names the rule it
// broke, never the data that broke it.
func describePgError(e *pgconn.PgError) string {
	var b strings.Builder
	fmt.Fprintf(&b, "postgres error (SQLSTATE %s", e.Code)
	if e.ConstraintName != "" {
		fmt.Fprintf(&b, ", constraint %s", e.ConstraintName)
	}
	if e.TableName != "" {
		fmt.Fprintf(&b, ", table %s", e.TableName)
	}
	if e.ColumnName != "" {
		fmt.Fprintf(&b, ", column %s", e.ColumnName)
	}
	b.WriteString(")")
	return b.String()
}

// walk calls f on err and on every error it wraps, through both Unwrap
// forms.
func walk(err error, f func(error)) {
	if err == nil {
		return
	}
	f(err)
	switch u := err.(type) { //nolint:errorlint // walking the tree by hand on purpose
	case interface{ Unwrap() []error }:
		for _, e := range u.Unwrap() {
			walk(e, f)
		}
	case interface{ Unwrap() error }:
		walk(u.Unwrap(), f)
	}
}
