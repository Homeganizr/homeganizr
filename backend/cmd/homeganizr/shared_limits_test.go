package main

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store/valkey/valkeytest"
)

// Two servers, one after the other, on one Valkey: the second refuses what the
// first paused, with the same answer.
func TestAPauseOutlastsTheServer(t *testing.T) {
	t.Parallel()
	space := valkeytest.New(t)
	server := func() appStack {
		limits := space.Open(t.Context(), t)
		return newAppStack(t, proxiedConfig(), func(w *wiring) { w.limits = limits })
	}
	before := server()
	before.createHousehold(t, "ada@example.com", "en")
	for range 5 {
		require.Equal(t, http.StatusUnauthorized, before.signInFrom(t, stranger, "ada@example.com", "guess"))
	}
	after := server()
	after.createHousehold(t, "ada@example.com", "en")
	rec := after.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "X-Forwarded-For", stranger)
	assert.Equal(t, http.StatusTooManyRequests, rec.Code)
	assert.Equal(t, "too_many_attempts", decodeError(t, rec).Code)
	assert.Equal(t, "60", rec.Header().Get("Retry-After"))
	assert.Equal(t, http.StatusOK, after.signInFrom(t, home, "ada@example.com", testPassword), "the member elsewhere is not held up")
}

// A server without the setting, as the released Compose files start it, or with
// one it cannot use, counts in memory and says so once.
func TestAServerWithoutValkeyStarts(t *testing.T) {
	t.Parallel()
	for name, tc := range map[string]struct{ url, level, line string }{
		"no setting":   {"", "INFO", "the sign-in and mail limits are counted in memory, and a restart forgets them: set valkey-url (HOMEGANIZR_VALKEY_URL) to keep them in Valkey"},
		"not a Valkey": {"http://:secret-value@cache", "WARN", "valkey-url (HOMEGANIZR_VALKEY_URL) cannot be used: the sign-in and mail limits are counted in memory, and a restart forgets them"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			logger, logs := logtest.New(t)
			limits, closeLimits := openLimits(observability.WithLogger(t.Context(), logger), tc.url)
			defer closeLimits()
			assert.Nil(t, limits)
			assert.Equal(t, tc.level, logs.One(tc.line).Level)
			assert.NotContains(t, logs.Text(), "secret-value")
		})
	}
}
