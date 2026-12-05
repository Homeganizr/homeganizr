package config_test

import (
	"testing"

	"github.com/spf13/pflag"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

func newFlags(t *testing.T, args ...string) *pflag.FlagSet {
	t.Helper()
	fs := pflag.NewFlagSet("test", pflag.ContinueOnError)
	config.AddFlags(fs)
	require.NoError(t, fs.Parse(args))
	return fs
}

func TestLoadPrecedence(t *testing.T) {
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	t.Setenv("HOMEGANIZR_ADDR", ":1111")
	t.Setenv("HOMEGANIZR_REPOSITORY_CACHE_ENABLED", "false")

	cfg, err := config.Load(newFlags(t, "--addr", ":2222"))
	require.NoError(t, err)
	assert.Equal(t, "postgres://env", cfg.DatabaseURL, "env applied")
	assert.Equal(t, ":2222", cfg.Addr, "flag beats env")
	assert.False(t, cfg.Repository.Cache.Enabled, "nested env var applied")
}

func TestRepositoryLayersDefaultToEnabled(t *testing.T) {
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://env")
	cfg, err := config.Load(newFlags(t))
	require.NoError(t, err)
	assert.True(t, cfg.Repository.Cache.Enabled)
	assert.True(t, cfg.Repository.Metrics.Enabled)
}

func TestLoadRequiresDatabaseURL(t *testing.T) {
	t.Setenv("HOMEGANIZR_DATABASE_URL", "")
	_, err := config.Load(newFlags(t))
	assert.Error(t, err)
}
