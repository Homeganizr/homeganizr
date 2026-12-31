package config_test

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

func demoEnv(t *testing.T, changes map[string]string) {
	t.Helper()
	clearEnv(t)
	env := map[string]string{"MODE": "public", "OWNER_EMAIL": "owner@example.test", "MEMBER_EMAIL": "member@example.test", "PASSWORD": "a demo password"}
	for name, value := range changes {
		env[name] = value
	}
	for name, value := range env {
		t.Setenv("HOMEGANIZR_DEMO_"+name, value)
	}
}

func TestAServerIsNoDemoUnlessToldTo(t *testing.T) {
	demoEnv(t, map[string]string{"MODE": "", "PASSWORD": "short", "RESET_INTERVAL": "1s"})
	cfg, err := config.Load(newFlags(t))
	require.NoError(t, err, "without a mode the other settings have no effect")
	assert.False(t, cfg.Demo.On())
	assert.False(t, cfg.Demo.Public())
	assert.ErrorContains(t, cfg.ValidateServe(), "HOMEGANIZR_SMTP_ADDR", "a normal server still needs its mail server")
}

func TestTheDemoSettings(t *testing.T) {
	for _, mode := range []string{config.DemoStore, config.DemoPublic} {
		demoEnv(t, map[string]string{"MODE": mode})
		t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://app@db/app")
		t.Setenv("HOMEGANIZR_PUBLIC_WEB_ORIGIN", "https://demo.example.test")
		cfg, err := config.Load(newFlags(t))
		require.NoError(t, err)
		assert.True(t, cfg.Demo.On())
		assert.Equal(t, mode == config.DemoPublic, cfg.Demo.Public())
		assert.Equal(t, 24*time.Hour, cfg.Demo.ResetInterval)
		require.NoError(t, cfg.ValidateServe(), "a demo needs no mail server")
		out := logged(t, cfg)
		assert.NotContains(t, out, "a demo password")
		assert.NotContains(t, out, "example.test")
	}
	for name, c := range map[string]struct{ setting, value, want string }{
		"unknown mode":      {"MODE", "open", "demo.mode (HOMEGANIZR_DEMO_MODE) must be store or public"},
		"short interval":    {"RESET_INTERVAL", "59s", "HOMEGANIZR_DEMO_RESET_INTERVAL"},
		"no owner":          {"OWNER_EMAIL", "", "HOMEGANIZR_DEMO_OWNER_EMAIL"},
		"no member":         {"MEMBER_EMAIL", "", "HOMEGANIZR_DEMO_MEMBER_EMAIL"},
		"one address twice": {"MEMBER_EMAIL", " OWNER@example.test", "HOMEGANIZR_DEMO_MEMBER_EMAIL"},
		"short password":    {"PASSWORD", "123456789", "HOMEGANIZR_DEMO_PASSWORD"},
	} {
		t.Run(name, func(t *testing.T) {
			demoEnv(t, map[string]string{c.setting: c.value})
			_, err := config.Load(newFlags(t))
			require.ErrorContains(t, err, c.want)
			assert.NotContains(t, err.Error(), "123456789")
		})
	}
}
