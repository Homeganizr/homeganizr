package config_test

import (
	"log/slog"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/spf13/pflag"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

// clearEnv removes every HOMEGANIZR_* variable the developer's shell, .env or
// CI may set, so that a test sees only what it sets itself.
func clearEnv(t *testing.T) {
	t.Helper()
	for _, kv := range os.Environ() {
		if name, _, _ := strings.Cut(kv, "="); strings.HasPrefix(name, "HOMEGANIZR_") {
			t.Setenv(name, "") // registers the restore
			require.NoError(t, os.Unsetenv(name))
		}
	}
}

func newFlags(t *testing.T, args ...string) *pflag.FlagSet {
	t.Helper()
	fs := pflag.NewFlagSet("test", pflag.ContinueOnError)
	config.AddFlags(fs)
	require.NoError(t, fs.Parse(args))
	return fs
}

func TestLoadPrecedence(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	t.Setenv("HOMEGANIZR_ADDR", ":1111")
	t.Setenv("HOMEGANIZR_REPOSITORY_CACHE_ENABLED", "false")

	cfg, err := config.Load(newFlags(t, "--addr", ":2222"))
	require.NoError(t, err)
	assert.Equal(t, config.DSN("postgres://env"), cfg.DatabaseURL, "env applied")
	assert.Equal(t, ":2222", cfg.Addr, "flag beats env")
	assert.False(t, cfg.Repository.Cache.Enabled, "nested env var applied")
}

func TestRepositoryLayersDefaultToEnabled(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	cfg, err := config.Load(newFlags(t))
	require.NoError(t, err)
	assert.True(t, cfg.Repository.Cache.Enabled)
	assert.True(t, cfg.Repository.Metrics.Enabled)
}

func TestDefaultsAreSane(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	cfg, err := config.Load(newFlags(t))
	require.NoError(t, err)
	assert.Equal(t, "127.0.0.1:9090", cfg.Metrics.Addr)
	assert.Equal(t, 5*time.Second, cfg.HTTP.ReadHeaderTimeout)
	assert.Equal(t, 30*time.Second, cfg.HTTP.ReadTimeout)
	assert.Equal(t, 30*time.Second, cfg.HTTP.WriteTimeout)
	assert.Equal(t, 2*time.Minute, cfg.HTTP.IdleTimeout)
	assert.Equal(t, 15*time.Second, cfg.HTTP.RequestTimeout)
	assert.Equal(t, 64<<10, cfg.HTTP.MaxHeaderBytes)
	assert.EqualValues(t, 1<<20, cfg.HTTP.MaxBodyBytes)
	assert.Equal(t, 10*time.Second, cfg.Database.StatementTimeout)
	assert.Equal(t, 30*time.Second, cfg.Database.IdleInTransactionTimeout)
	assert.Equal(t, 200*time.Millisecond, cfg.Database.SlowQueryThreshold)
	assert.Equal(t, "info", cfg.Log.Level)
	assert.Equal(t, slog.LevelInfo, cfg.Log.SlogLevel())
}

func TestLogLevelFromEnvironment(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	t.Setenv("HOMEGANIZR_LOG_LEVEL", "debug")
	t.Setenv("HOMEGANIZR_DATABASE_SLOW_QUERY_THRESHOLD", "50ms")
	cfg, err := config.Load(newFlags(t))
	require.NoError(t, err)
	assert.Equal(t, slog.LevelDebug, cfg.Log.SlogLevel())
	assert.Equal(t, 50*time.Millisecond, cfg.Database.SlowQueryThreshold)
}

func TestAnUnknownLogLevelIsRejected(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	_, err := config.Load(newFlags(t, "--log.level", "verbose"))
	require.Error(t, err)
	assert.Contains(t, err.Error(), "log.level")
}

func TestMetricsAndHTTPSettingsFromEnvironment(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	t.Setenv("HOMEGANIZR_METRICS_ADDR", "0.0.0.0:9191")
	t.Setenv("HOMEGANIZR_HTTP_REQUEST_TIMEOUT", "3s")
	t.Setenv("HOMEGANIZR_HTTP_MAX_BODY_BYTES", "2048")
	cfg, err := config.Load(newFlags(t))
	require.NoError(t, err)
	assert.Equal(t, "0.0.0.0:9191", cfg.Metrics.Addr)
	assert.Equal(t, 3*time.Second, cfg.HTTP.RequestTimeout)
	assert.EqualValues(t, 2048, cfg.HTTP.MaxBodyBytes)
}

func TestNonPositiveLimitsAreRejected(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	_, err := config.Load(newFlags(t, "--http.write-timeout", "0s", "--http.max-body-bytes", "0"))
	require.Error(t, err)
	assert.Contains(t, err.Error(), "http.write-timeout")
	assert.Contains(t, err.Error(), "http.max-body-bytes")
}

// Each command requires its own connection, and only its own: serve the
// application role's, migrate the migration role's and a role name.
func TestEachCommandRequiresItsOwnConnection(t *testing.T) {
	clearEnv(t)
	cfg, err := config.Load(newFlags(t))
	require.NoError(t, err)
	assert.ErrorContains(t, cfg.ValidateServe(), "database-url")
	assert.ErrorContains(t, cfg.ValidateMigrate(), "migrate.database-url")
	assert.Equal(t, "homeganizr_app", cfg.Migrate.AppRole, "the default role name")

	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://app@db/app")
	cfg, err = config.Load(newFlags(t))
	require.NoError(t, err)
	require.NoError(t, cfg.ValidateServe())
	require.Error(t, cfg.ValidateMigrate(), "the application role's URL is not the migration role's")

	t.Setenv("HOMEGANIZR_MIGRATE_DATABASE_URL", "postgres://admin@db/app")
	t.Setenv("HOMEGANIZR_MIGRATE_APP_ROLE", "my_app")
	cfg, err = config.Load(newFlags(t))
	require.NoError(t, err)
	require.NoError(t, cfg.ValidateMigrate())
	assert.Equal(t, config.DSN("postgres://admin@db/app"), cfg.Migrate.DatabaseURL)
	assert.Equal(t, "my_app", cfg.Migrate.AppRole)
}

// The application role's name must be a plain identifier.
func TestTheAppRoleNameIsAPlainIdentifier(t *testing.T) {
	clearEnv(t)
	t.Setenv("HOMEGANIZR_MIGRATE_DATABASE_URL", "postgres://admin@db/app")
	for _, bad := range []string{"App", "1app", "app-role", `app"; DROP TABLE x; --`, strings.Repeat("a", 64)} {
		t.Setenv("HOMEGANIZR_MIGRATE_APP_ROLE", bad)
		cfg, err := config.Load(newFlags(t))
		require.NoError(t, err)
		assert.ErrorContains(t, cfg.ValidateMigrate(), "migrate.app-role", bad)
	}
}
