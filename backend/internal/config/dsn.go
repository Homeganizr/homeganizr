package config

import (
	"fmt"
	"io"
	"log/slog"
	"net/url"
	"regexp"
	"strconv"
	"strings"
)

// DSN is a connection URL (database, Valkey). It is never logged or printed
// with its credentials: String, LogValue and MarshalText give the URL
// without user, password and query values (except a few known-harmless
// ones), or HiddenDSN when it cannot be read with confidence. Pass
// string(dsn) to the driver.
type DSN string

// HiddenDSN is what a DSN prints as when it cannot be parsed with
// confidence: a fixed text, never part of the input.
const HiddenDSN = "[unparseable DSN, hidden]"

// redacted replaces a query value that is not known to be harmless.
const redacted = "redacted"

// harmlessParams are connection URL query parameters whose values are shown
// (when plain).
var harmlessParams = map[string]bool{
	"sslmode":              true,
	"connect_timeout":      true,
	"application_name":     true,
	"target_session_attrs": true,
	"pool_max_conns":       true,
	"channel_binding":      true,
	"load_balance_hosts":   true,
	"gssencmode":           true,
}

// secretParams are known connection URL query parameters whose values are
// never shown, only their names. A parameter that is neither harmless nor
// known here hides the whole DSN: its name may be the tail of a password
// holding an unescaped "&".
var secretParams = map[string]bool{
	"password":                   true,
	"sslpassword":                true,
	"sslkey":                     true,
	"sslcert":                    true,
	"sslrootcert":                true,
	"sslsni":                     true,
	"user":                       true,
	"host":                       true,
	"port":                       true,
	"dbname":                     true,
	"options":                    true,
	"passfile":                   true,
	"service":                    true,
	"servicefile":                true,
	"search_path":                true,
	"timezone":                   true,
	"pool_min_conns":             true,
	"pool_max_conn_lifetime":     true,
	"pool_max_conn_idle_time":    true,
	"pool_health_check_period":   true,
	"default_query_exec_mode":    true,
	"statement_cache_capacity":   true,
	"description_cache_capacity": true,
	"db":                         true,
	"protocol":                   true,
	"client_name":                true,
	"dial_timeout":               true,
	"read_timeout":               true,
	"write_timeout":              true,
}

// The strict shape of what a DSN prints once its user info is removed:
// scheme, one or more host[:port] (a name, IPv4 or bracketed IPv6, a numeric
// port), an optional plain database path, an optional query of key=value
// pairs. No fragment, no space, nothing else.
var (
	schemeRe     = regexp.MustCompile(`^[a-z][a-z0-9+.-]*$`)
	hostRe       = regexp.MustCompile(`^([A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(:[0-9]{1,5})?$`)
	pathRe       = regexp.MustCompile(`^(/[A-Za-z0-9_.-]*)?$`)
	keyRe        = regexp.MustCompile(`^[a-z_]+$`)
	plainValueRe = regexp.MustCompile(`^[A-Za-z0-9_.-]*$`)
)

// dsnParts is a URL DSN split as a driver splits it: the user info ends at
// the last @ of the authority, and the authority ends at the first /, ? or #.
type dsnParts struct {
	scheme, userinfo, hosts, path, query, fragment string
	hasFragment, hasPath                           bool
}

// split splits d, or reports false when it is not a URL (no "scheme://").
func (d DSN) split() (dsnParts, bool) {
	var p dsnParts
	scheme, rest, ok := strings.Cut(string(d), "://")
	if !ok {
		return p, false
	}
	p.scheme = scheme
	rest, p.fragment, p.hasFragment = strings.Cut(rest, "#")
	rest, p.query, _ = strings.Cut(rest, "?")
	authority := rest
	if i := strings.Index(rest, "/"); i >= 0 {
		authority, p.path, p.hasPath = rest[:i], rest[i:], true
	}
	if i := strings.LastIndex(authority, "@"); i >= 0 {
		p.userinfo, authority = authority[:i], authority[i+1:]
	}
	p.hosts = authority
	return p, true
}

// ambiguity says what makes d a URL that does not split as it was meant to,
// or "" when it splits cleanly. It is what a /, # or ? left unescaped in a
// password produces: the rest of the password lands in the database path, a
// fragment or a query parameter, and a driver may print it. An @ in the user
// info or in a query value is legitimate.
func (d DSN) ambiguity() string {
	p, ok := d.split()
	if !ok {
		return ""
	}
	switch {
	case p.hasFragment:
		return "a # (fragment)"
	case !p.hasPath && strings.Contains(p.query, "@"):
		// The authority ended at a ? and an @ follows: a ? left in the user
		// or password, whose start would print as host:port.
		return "an @ in the query of an address with no database path"
	case strings.Contains(p.path, "@"):
		return "an @ in the database path"
	}
	if p.query != "" {
		for kv := range strings.SplitSeq(p.query, "&") {
			if kv == "" {
				continue // a trailing or doubled &: nothing there
			}
			if k, _, ok := strings.Cut(kv, "="); !ok || strings.Contains(k, "@") {
				return "a query parameter without = or with an @ in its name"
			}
		}
	}
	return ""
}

// LogValue is the URL without credentials.
func (d DSN) LogValue() slog.Value { return slog.StringValue(d.String()) }

// MarshalText is the URL without credentials, so that encoding the
// configuration (JSON, YAML) never leaks them either.
func (d DSN) MarshalText() ([]byte, error) { return []byte(d.String()), nil }

// GoString is the URL without credentials, quoted, so that %#v never leaks
// them, alone or inside a struct.
func (d DSN) GoString() string { return strconv.Quote(d.String()) }

// Format applies any verb and flag (%x, %q, %10s, %#v, ...) to the URL
// without credentials, never to the raw value.
func (d DSN) Format(f fmt.State, verb rune) {
	if verb == 'v' && f.Flag('#') {
		_, _ = io.WriteString(f, d.GoString())
		return
	}
	_, _ = fmt.Fprintf(f, fmt.FormatString(f, verb), d.String())
}

// String is the URL without credentials, so that %v and %s never leak them.
//
// The user info is removed from the authority only. What remains must have
// the strict shape above, or the whole value is HiddenDSN: the key=value
// form, a missing scheme, a fragment, a bad port, an odd path. Query values
// are shown only for a few harmless keys, and only when they are plain.
func (d DSN) String() string {
	if d == "" {
		return ""
	}
	p, ok := d.split()
	p.scheme = strings.ToLower(p.scheme) // schemes are case-insensitive
	// What the start-up check refuses never prints either: part of the
	// user or password could be read as a host.
	if !ok || d.ambiguity() != "" || !schemeRe.MatchString(p.scheme) || p.hasFragment || !pathRe.MatchString(p.path) {
		return HiddenDSN
	}
	if strings.ContainsAny(p.hosts+p.query, " \t\r\n\\") {
		return HiddenDSN
	}
	// No host in the authority is fine when the query names it (a unix
	// socket: postgres:///app?host=/var/run/postgresql).
	socket := p.hosts == "" && strings.Contains("&"+p.query, "&host=")
	for h := range strings.SplitSeq(p.hosts, ",") {
		if !socket && !hostRe.MatchString(h) {
			return HiddenDSN
		}
	}
	query, ok := maskQuery(p.query)
	if !ok {
		return HiddenDSN
	}
	return p.scheme + "://" + p.hosts + p.path + query
}

// maskQuery returns the query, with "?", values masked unless their key is
// harmless and the value plain. It reports false for anything but plain
// key=value pairs.
func maskQuery(raw string) (string, bool) {
	if raw == "" {
		return "", true
	}
	q, err := url.ParseQuery(raw)
	if err != nil {
		return "", false
	}
	for k, vs := range q {
		if !keyRe.MatchString(k) || len(vs) != 1 || !strings.Contains(raw, k+"=") || !harmlessParams[k] && !secretParams[k] {
			return "", false
		}
		if !harmlessParams[k] || !plainValueRe.MatchString(vs[0]) {
			q[k] = []string{redacted}
		}
	}
	if len(q) == 0 {
		return "", true // only empty pieces ("?&")
	}
	return "?" + q.Encode(), true
}
