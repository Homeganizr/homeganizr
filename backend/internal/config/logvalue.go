package config

import (
	"log/slog"
	"net/url"
	"reflect"
	"strings"
	"time"
)

// DSN is a connection URL (database, Valkey). It is never logged or printed
// with its credentials: LogValue and String give the URL without user,
// password and query values (except a few known-harmless ones). Pass
// string(dsn) to the driver.
type DSN string

// redacted replaces whatever cannot be shown.
const redacted = "redacted"

// harmlessParams are connection URL query parameters whose values are shown.
var harmlessParams = map[string]bool{
	"sslmode":              true,
	"connect_timeout":      true,
	"application_name":     true,
	"target_session_attrs": true,
	"pool_max_conns":       true,
}

// LogValue is the URL without credentials.
func (d DSN) LogValue() slog.Value { return slog.StringValue(d.String()) }

// String is the URL without credentials, so that %v and %s never leak them.
func (d DSN) String() string {
	raw := string(d)
	if raw == "" {
		return ""
	}
	u, err := url.Parse(raw)
	if err != nil || u.Scheme == "" || u.Host == "" {
		// A keyword/value connection string ("host=... password=...") or
		// something unparsable: nothing of it is shown.
		return redacted
	}
	u.User = nil
	u.Fragment = ""
	q := u.Query()
	for k := range q {
		if !harmlessParams[k] {
			q[k] = []string{redacted}
		}
	}
	u.RawQuery = q.Encode()
	return u.String()
}

// LogValue is the effective configuration as one group, keyed like the
// configuration (dashes as underscores), secrets masked by their own types.
// It is built from the struct, so a field added later is logged without
// anyone remembering to add it here, and masked if its type masks itself.
func (c Config) LogValue() slog.Value { return structValue(reflect.ValueOf(c)) }

var (
	logValuerType = reflect.TypeFor[slog.LogValuer]()
	durationType  = reflect.TypeFor[time.Duration]()
)

func structValue(v reflect.Value) slog.Value {
	t := v.Type()
	attrs := make([]slog.Attr, 0, t.NumField())
	for i := range t.NumField() {
		f := t.Field(i)
		if !f.IsExported() {
			continue
		}
		key, _, _ := strings.Cut(f.Tag.Get("mapstructure"), ",")
		if key == "" {
			key = f.Name
		}
		// The keys are the configuration's own, from the struct tags.
		attrs = append(attrs, slog.Attr{Key: strings.ReplaceAll(key, "-", "_"), Value: fieldValue(v.Field(i))}) //nolint:sloglint // see above
	}
	return slog.GroupValue(attrs...)
}

func fieldValue(v reflect.Value) slog.Value {
	switch {
	case v.Type().Implements(logValuerType):
		return v.Interface().(slog.LogValuer).LogValue()
	case v.Type() == durationType:
		return slog.StringValue(time.Duration(v.Int()).String())
	case v.Kind() == reflect.Struct:
		return structValue(v)
	}
	return slog.AnyValue(v.Interface())
}
