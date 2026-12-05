package config

import (
	"log/slog"
	"reflect"
	"testing"

	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
)

const (
	leak      = "s3cretleak"
	keyConfig = "config"
)

type smtp struct {
	URL DSN `mapstructure:"url"`
}

type overlay struct {
	Replicas   []DSN             `mapstructure:"replicas"`
	Backup     [1]DSN            `mapstructure:"backup"`
	SessionKey []byte            `mapstructure:"session-key"`
	Headers    map[string]DSN    `mapstructure:"headers"`
	Labels     map[string]string `mapstructure:"labels"`
	Ports      map[int]string    `mapstructure:"ports"`
	SMTP       *smtp             `mapstructure:"smtp"`
	NoSMTP     *smtp             `mapstructure:"nosmtp"`
	Hook       any               `mapstructure:"hook"`
	Done       chan struct{}     `mapstructure:"done"`
	Ratio      complex64         `mapstructure:"ratio"`
	Nested     struct {
		URL  DSN    `mapstructure:"url"`
		Name string `mapstructure:"name"`
	} `mapstructure:"nested"`
	PtrURL *DSN `mapstructure:"ptr-url"`
	Count  *int `mapstructure:"count"`
}

// Every kind is walked or masked: nothing reaches the log through a
// container, a pointer or a kind the code does not know.
func TestLogValueWalksOrMasksEveryKind(t *testing.T) {
	url := DSN("postgres://u:" + leak + "@db/app")
	o := overlay{
		Replicas:   []DSN{url, url},
		Backup:     [1]DSN{url},
		SessionKey: []byte(leak),
		Headers:    map[string]DSN{"primary": url},
		Labels:     map[string]string{"env": leak},
		Ports:      map[int]string{1: leak},
		SMTP:       &smtp{URL: url},
		Hook:       leak,
		Done:       make(chan struct{}),
		PtrURL:     &url,
	}
	o.Nested.URL = url
	o.Nested.Name = "plain"
	count := 3
	o.Count = &count
	logger, rec := logtest.New(t)
	logger.LogAttrs(t.Context(), slog.LevelInfo, "configuration loaded", slog.Any(keyConfig, structValue(reflect.ValueOf(o))))
	out := rec.Text()

	assert.NotContains(t, out, leak)
	assert.Contains(t, out, `"replicas":{"0":"postgres://db/app","1":"postgres://db/app"}`)
	assert.Contains(t, out, `"headers":{"primary":"postgres://db/app"}`)
	assert.Contains(t, out, `"backup":{"0":"postgres://db/app"}`)
	assert.Contains(t, out, `"smtp":{"url":"postgres://db/app"}`)
	assert.Contains(t, out, `"labels":{"env":"redacted"}`)
	assert.Contains(t, out, `"ports":"redacted"`)
	assert.Contains(t, out, `"done":"redacted"`)
	assert.Contains(t, out, `"ratio":"redacted"`)
	assert.Contains(t, out, `"nested":{"url":"postgres://db/app","name":"plain"}`)
	assert.Contains(t, out, `"ptr_url":"postgres://db/app"`)
	assert.Contains(t, out, `"count":3`)
	assert.Contains(t, out, `"nosmtp":null`)
	assert.Contains(t, out, `"session_key":"redacted"`)
	assert.Contains(t, out, `"hook":"redacted"`)
}
