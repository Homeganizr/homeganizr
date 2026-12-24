package config_test

import (
	"os"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/spf13/pflag"
	"github.com/spf13/viper"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// The message an operator reads in the log names the setting, and never the
// value given.
func TestASettingThatCannotWorkIsNamedInTheLog(t *testing.T) {
	for name, tc := range map[string]struct{ value, message string }{
		"HOMEGANIZR_HTTP_UPLOAD_TIMEOUT":             {"soon", "http.upload-timeout (HOMEGANIZR_HTTP_UPLOAD_TIMEOUT) must be a duration such as 90s or 3m"},
		"HOMEGANIZR_PICTURES_UPLOAD_RATE_PER_MINUTE": {"ten", "pictures.upload-rate-per-minute (HOMEGANIZR_PICTURES_UPLOAD_RATE_PER_MINUTE) must be a whole number"},
		"HOMEGANIZR_PICTURES_S3_PATH_STYLE":          {"maybe", "pictures.s3.path-style (HOMEGANIZR_PICTURES_S3_PATH_STYLE) must be true or false"},
		"HOMEGANIZR_PICTURES_UPLOAD_BURST":           {"0", "pictures.upload-burst (HOMEGANIZR_PICTURES_UPLOAD_BURST) must be positive"},
		"HOMEGANIZR_LIVE_PING_INTERVAL":              {"5ms", "live.ping-interval (HOMEGANIZR_LIVE_PING_INTERVAL) must be at least one second"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Setenv(name, tc.value)
			fs := pflag.NewFlagSet("test", pflag.ContinueOnError)
			config.AddFlags(fs)
			_, err := config.Load(fs)
			require.Error(t, err)
			assert.Equal(t, "invalid configuration: "+tc.message, observability.Err(err).Value.String())
		})
	}
}

// An operator sets the app through deploy/.env, and only what the compose file
// passes on reaches it: every setting that is an operator's to choose is in both,
// with the app's own default.
func TestTheProductionStackPassesTheOperatorsSettings(t *testing.T) {
	t.Parallel()
	// What an operator cannot set, and why.
	fixed := map[string]string{
		"pictures.dir": "the image sets it to the folder the stack's volume is mounted on",
	}

	compose := viper.New()
	compose.SetConfigFile("../../../deploy/compose.yaml")
	require.NoError(t, compose.ReadInConfig())
	// viper's keys are in lower case.
	passed := compose.GetStringMapString("services.homeganizr.environment")
	example, err := os.ReadFile("../../../deploy/.env.example")
	require.NoError(t, err)

	fs := pflag.NewFlagSet("test", pflag.ContinueOnError)
	config.AddFlags(fs)
	settings := []string{"agent-tokens.", "counters.", "invites.", "live.", "password-resets.", "passwords.", "pictures.", "places.", "setup.", "sign-in.", "sweep.",
		"http.upload-timeout", "log.level", "session.cookie-secure", "smtp.timeout"}
	checked := 0
	fs.VisitAll(func(f *pflag.Flag) {
		if !slices.ContainsFunc(settings, func(s string) bool { return strings.HasPrefix(f.Name, s) }) {
			return
		}
		if _, ok := fixed[f.Name]; ok {
			return
		}
		checked++
		name := "HOMEGANIZR_" + strings.ToUpper(strings.NewReplacer(".", "_", "-", "_").Replace(f.Name))

		value, ok := strings.CutPrefix(passed[strings.ToLower(name)], "${"+name+":-")
		if assert.True(t, ok, "deploy/compose.yaml: the app's environment must have %s: ${%[1]s:-default}", name) {
			assertDefault(t, f, strings.TrimSuffix(value, "}"), "deploy/compose.yaml")
		}
		line := regexp.MustCompile(`(?m)^` + name + `=(.*)$`).FindSubmatch(example)
		if assert.NotNil(t, line, "deploy/.env.example must list %s", name) {
			assertDefault(t, f, string(line[1]), "deploy/.env.example")
		}
	})
	assert.NotZero(t, checked)
}

// The postgres image declares a volume for its data. A service made from it
// that mounts nothing there leaves an empty anonymous volume on the host.
func TestNoPostgresImageServiceLeavesAnAnonymousVolume(t *testing.T) {
	t.Parallel()
	const data = "/var/lib/postgresql"
	compose := viper.New()
	compose.SetConfigFile("../../../deploy/compose.yaml")
	require.NoError(t, compose.ReadInConfig())

	checked := 0
	for name := range compose.GetStringMap("services") {
		service := "services." + name + "."
		if !strings.HasPrefix(compose.GetString(service+"image"), "postgres:") {
			continue
		}
		checked++
		mounted := slices.Contains(compose.GetStringSlice(service+"tmpfs"), data)
		if volumes, ok := compose.Get(service + "volumes").([]any); ok {
			for _, v := range volumes {
				s, short := v.(string)
				mounted = mounted || short && strings.HasSuffix(s, ":"+data)
			}
		}
		assert.True(t, mounted, "deploy/compose.yaml: %s must mount a volume or a tmpfs on %s", name, data)
	}
	assert.NotZero(t, checked)
}

func assertDefault(t *testing.T, f *pflag.Flag, value, file string) {
	t.Helper()
	if f.Value.Type() == "duration" {
		d, err := time.ParseDuration(value)
		if assert.NoError(t, err, "%s: %s", file, f.Name) {
			assert.Equal(t, f.DefValue, d.String(), "%s: the default of %s", file, f.Name)
		}
		return
	}
	assert.Equal(t, f.DefValue, value, "%s: the default of %s", file, f.Name)
}
