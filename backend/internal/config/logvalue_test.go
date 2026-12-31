package config_test

import (
	"log/slog"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
)

// plainStrings are the configuration's string fields that hold no maskedValue and
// are logged as they are, by their path in the struct. A new string field
// must be added here, or use a type that masks itself (config.DSN): the
// test below fails until it is classified.
var plainStrings = map[string]bool{
	"Addr":         true,
	"Log.Level":    true,
	"Metrics.Addr": true,
	// A role name, not a secret: the password is in the URL.
	"Migrate.AppRole": true,
	// Proxy addresses, not secrets.
	"HTTP.TrustedProxies": true,
	// Where pictures are kept; the keys and the address mask themselves.
	"Pictures.Storage":   true,
	"Pictures.Dir":       true,
	"Pictures.S3.Region": true,
	"Pictures.S3.Bucket": true,
	"Demo.Mode":          true,
}

const (
	maskedValue = "value-that-must-not-be-logged"
	keyConfig   = "config"
)

// fill sets every string field of v (a struct, walked recursively) to a
// value that carries the maskedValue: a URL with credentials for a DSN, the
// maskedValue itself otherwise. It returns the path of every string field.
func fill(t *testing.T, v reflect.Value, prefix string) []string {
	t.Helper()
	var paths []string
	for i := range v.NumField() {
		f, field := v.Type().Field(i), v.Field(i)
		path := prefix + f.Name
		switch {
		case field.Type() == reflect.TypeFor[config.DSN]():
			field.SetString("postgres://admin:" + maskedValue + "@db.internal:5432/app?sslmode=require&password=" + maskedValue)
			paths = append(paths, path)
		case field.Kind() == reflect.String:
			field.SetString(maskedValue + "-" + path)
			paths = append(paths, path)
		case field.Kind() == reflect.Struct && field.Type() != reflect.TypeFor[time.Duration]():
			paths = append(paths, fill(t, field, path+".")...)
		}
	}
	return paths
}

func logged(t *testing.T, cfg config.Config) string {
	t.Helper()
	logger, rec := logtest.New(t)
	logger.LogAttrs(t.Context(), slog.LevelInfo, "configuration loaded", slog.Any(keyConfig, cfg))
	return rec.Text()
}

// Every string field is either known to be harmless or masked: a field added
// later that holds a maskedValue in a plain string fails here.
func TestNoSecretReachesTheLog(t *testing.T) {
	var cfg config.Config
	paths := fill(t, reflect.ValueOf(&cfg).Elem(), "")
	out := logged(t, cfg)

	for _, p := range paths {
		if plainStrings[p] {
			assert.Contains(t, out, maskedValue+"-"+p, "a harmless field is logged as it is")
			continue
		}
		v := reflect.ValueOf(cfg)
		for _, name := range strings.Split(p, ".") {
			v = v.FieldByName(name)
		}
		assert.True(t, maskingTypes[v.Type()],
			"string field %s is neither listed as harmless in plainStrings nor of a type that masks itself", p)
	}
	// The maskedValue appears only in the fields listed as harmless.
	assert.Equal(t, len(plainStrings), strings.Count(out, maskedValue), out)
	assert.NotContains(t, out, "admin")
}

func TestDatabaseURLIsLoggedWithoutCredentials(t *testing.T) {
	cfg := config.Config{DatabaseURL: "postgres://admin:" + maskedValue + "@db.internal:5432/app?sslmode=require&password=" + maskedValue}
	out := logged(t, cfg)
	assert.Contains(t, out, `"database_url":"postgres://db.internal:5432/app?password=redacted&sslmode=require"`)
	assert.NotContains(t, out, maskedValue)
	assert.NotContains(t, out, "admin")
}

func TestDSNNeverPrintsItsCredentials(t *testing.T) {
	for _, raw := range []string{
		"postgres://admin:" + maskedValue + "@db/app",
		"host=db user=admin password=" + maskedValue,
		"postgres://admin:" + maskedValue + "@[::1",
		"redis://:" + maskedValue + "@cache:6379/0",
	} {
		d := config.DSN(raw)
		assert.NotContains(t, d.String(), maskedValue, raw)
		assert.NotContains(t, d.LogValue().String(), maskedValue, raw)
	}
	assert.Empty(t, config.DSN("").String())
}

// The effective configuration is one group keyed like the configuration.
func TestConfigLogsEveryGroup(t *testing.T) {
	out := logged(t, config.Config{
		Addr:     ":8080",
		Database: config.DatabaseConfig{MaxConns: 10, SlowQueryThreshold: 200 * time.Millisecond},
		Log:      config.LogConfig{Level: "debug"},
	})
	for _, want := range []string{`"addr":":8080"`, `"max_conns":10`, `"slow_query_threshold":"200ms"`, `"log":{"level":"debug"}`, `"repository":{"cache":{"enabled":false}`} {
		assert.Contains(t, out, want)
	}
	require.NotContains(t, out, "max-conns", "keys use underscores")
}
