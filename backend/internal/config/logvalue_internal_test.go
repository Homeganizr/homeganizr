package config

import (
	"log/slog"
	"reflect"
	"strings"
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
	PtrURL  *DSN              `mapstructure:"ptr-url"`
	Count   *int              `mapstructure:"count"`
	Weights map[DSN]int       `mapstructure:"weights"`
	Key     ptrSecret         `mapstructure:"key"`
	KeyPtr  *ptrSecret        `mapstructure:"key-ptr"`
	Keys    []ptrSecret       `mapstructure:"keys"`
	ByKey   map[ptrSecret]int `mapstructure:"by-key"`
}

// ptrSecret masks itself with a pointer receiver: it must be masked held by
// value too.
type ptrSecret string

func (s *ptrSecret) LogValue() slog.Value { return slog.StringValue("hidden-secret") }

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
	o.Weights = map[DSN]int{DSN("postgres://u:" + leak + "@r/db"): 1}
	o.Key = ptrSecret(leak)
	key := ptrSecret(leak)
	o.KeyPtr = &key
	o.Keys = []ptrSecret{ptrSecret(leak)}
	o.ByKey = map[ptrSecret]int{ptrSecret(leak): 2}
	o.Nested.URL = url
	o.Nested.Name = "plain"
	count := 3
	o.Count = &count
	logger, rec := logtest.New(t)
	logger.LogAttrs(t.Context(), slog.LevelInfo, "configuration loaded", slog.Any(keyConfig, structValue(reflect.ValueOf(o))))
	out := rec.Text()

	assert.NotContains(t, out, leak)
	assert.Contains(t, out, `"replicas":{"0":"postgres://db/app","1":"postgres://db/app"}`)
	assert.Contains(t, out, `"headers":{"0":{"key":"redacted","value":"postgres://db/app"}}`)
	assert.Contains(t, out, `"weights":{"0":{"key":"postgres://r/db","value":1}}`)
	assert.Contains(t, out, `"key":"hidden-secret"`)
	assert.Contains(t, out, `"key_ptr":"hidden-secret"`)
	assert.Contains(t, out, `"keys":{"0":"hidden-secret"}`)
	assert.Contains(t, out, `"by_key":{"0":{"key":"hidden-secret","value":2}}`)
	assert.Contains(t, out, `"backup":{"0":"postgres://db/app"}`)
	assert.Contains(t, out, `"smtp":{"url":"postgres://db/app"}`)
	assert.Contains(t, out, `"labels":{"0":{"key":"redacted","value":"redacted"}}`)
	assert.Contains(t, out, `"ports":{"0":{"key":1,"value":"redacted"}}`)
	assert.Contains(t, out, `"done":"redacted"`)
	assert.Contains(t, out, `"ratio":"redacted"`)
	assert.Contains(t, out, `"nested":{"url":"postgres://db/app","name":"plain"}`)
	assert.Contains(t, out, `"ptr_url":"postgres://db/app"`)
	assert.Contains(t, out, `"count":3`)
	assert.Contains(t, out, `"nosmtp":null`)
	assert.Contains(t, out, `"session_key":"redacted"`)
	assert.Contains(t, out, `"hook":"redacted"`)
}

// The ambiguity check finds every DSN field by reflection, wherever it is:
// a field added later is checked without anyone listing it.
func TestEveryDSNFieldIsCheckedForAmbiguity(t *testing.T) {
	bad := DSN("postgres://u:5/" + leak + "@h/db")
	type nested struct {
		URL DSN `mapstructure:"url"`
	}
	v := struct {
		Main     DSN            `mapstructure:"main-url"`
		SMTP     *nested        `mapstructure:"smtp"`
		Replicas []DSN          `mapstructure:"replicas"`
		Named    map[string]DSN `mapstructure:"named"`
		Weights  map[DSN]int    `mapstructure:"weights"`
	}{Main: "postgres://h/db", SMTP: &nested{URL: bad}, Replicas: []DSN{"postgres://h/db", bad}, Named: map[string]DSN{"x": bad}, Weights: map[DSN]int{bad: 1}}
	errs := ambiguousDSNs(reflect.ValueOf(v), "")
	var names []string
	for _, e := range errs {
		assert.NotContains(t, e.Error(), leak)
		names = append(names, strings.SplitN(e.Error(), " ", 2)[0])
	}
	assert.ElementsMatch(t, []string{"smtp.url", "replicas[1]", "named{}", "weights{key}"}, names)
}
