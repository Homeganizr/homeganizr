package config

import (
	"log/slog"
	"net/url"
	"regexp"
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

// harmlessParams are connection URL query parameters whose values are shown.
var harmlessParams = map[string]bool{
	"sslmode":              true,
	"connect_timeout":      true,
	"application_name":     true,
	"target_session_attrs": true,
	"pool_max_conns":       true,
}

// The strict shape a printed DSN must have once its credentials are cut off:
// scheme, one or more host[:port] (a name, IPv4 or bracketed IPv6, a numeric
// port), an optional plain path, an optional query. No fragment, no space,
// nothing else.
var (
	schemeRe = regexp.MustCompile(`^[a-z][a-z0-9+.-]*$`)
	hostRe   = regexp.MustCompile(`^([A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(:[0-9]{1,5})?$`)
	pathRe   = regexp.MustCompile(`^(/[A-Za-z0-9_.-]*)?$`)
	keyRe    = regexp.MustCompile(`^[a-z_]+$`)
)

// ambiguous reports whether d is a URL whose user or password seems to hold
// an unescaped "/", "?" or "#": an "@" after the first of them. A driver
// reads such a URL differently from what was meant (the rest of the password
// becomes the database name, a query or a fragment) and may print that part.
func (d DSN) ambiguous() bool {
	_, rest, ok := strings.Cut(string(d), "://")
	if !ok {
		return false
	}
	end := strings.IndexAny(rest, "/?#")
	return end >= 0 && strings.LastIndex(rest, "@") > end
}

// LogValue is the URL without credentials.
func (d DSN) LogValue() slog.Value { return slog.StringValue(d.String()) }

// MarshalText is the URL without credentials, so that encoding the
// configuration (JSON, YAML) never leaks them either.
func (d DSN) MarshalText() ([]byte, error) { return []byte(d.String()), nil }

// String is the URL without credentials, so that %v and %s never leak them.
//
// Everything up to the last "@" is dropped, wherever it is: a password may
// hold an unescaped "/", "?", "#" or "@", and nothing of it must survive.
// What remains must have the strict shape above, or the whole value is
// HiddenDSN: the key=value form, a missing scheme, a fragment, a bad port.
func (d DSN) String() string {
	raw := string(d)
	if raw == "" {
		return ""
	}
	scheme, rest, ok := strings.Cut(raw, "://")
	if !ok || !schemeRe.MatchString(scheme) {
		return HiddenDSN
	}
	if i := strings.LastIndex(rest, "@"); i >= 0 {
		rest = rest[i+1:]
	}
	if strings.ContainsAny(rest, "# \t\r\n\\") {
		return HiddenDSN
	}
	rest, rawQuery, _ := strings.Cut(rest, "?")
	hosts, path := rest, ""
	if i := strings.Index(rest, "/"); i >= 0 {
		hosts, path = rest[:i], rest[i:]
	}
	if !pathRe.MatchString(path) {
		return HiddenDSN
	}
	for h := range strings.SplitSeq(hosts, ",") {
		if !hostRe.MatchString(h) {
			return HiddenDSN
		}
	}
	query, ok := maskQuery(rawQuery)
	if !ok {
		return HiddenDSN
	}
	return scheme + "://" + hosts + path + query
}

// maskQuery returns the query, with "?", values masked unless harmless. It
// reports false for anything but plain key=value pairs.
func maskQuery(raw string) (string, bool) {
	if raw == "" {
		return "", true
	}
	q, err := url.ParseQuery(raw)
	if err != nil {
		return "", false
	}
	for k, vs := range q {
		if !keyRe.MatchString(k) || len(vs) != 1 || !strings.Contains(raw, k+"=") {
			return "", false
		}
		if !harmlessParams[k] {
			q[k] = []string{redacted}
		}
	}
	return "?" + q.Encode(), true
}
