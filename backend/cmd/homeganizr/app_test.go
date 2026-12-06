package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// clock is a settable clock, shared by every service of an app stack.
type clock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *clock) Now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.t
}

func (c *clock) Advance(d time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.t = c.t.Add(d)
}

// appConfig is the configuration of an app stack: the defaults, with a
// creation limit high enough for a test to create several households.
func appConfig(httpCfg config.HTTPConfig) config.Config {
	return config.Config{
		HTTP:       httpCfg,
		Database:   config.DatabaseConfig{SlowQueryThreshold: time.Hour},
		Session:    config.SessionConfig{CookieSecure: true},
		Households: config.HouseholdsConfig{CreationOpen: true, CreationLimit: 50, CreationWindow: time.Hour},
		Preview:    config.PreviewConfig{RatePerMinute: 600, Burst: 100},
		Passwords:  config.PasswordsConfig{MaxConcurrent: 4},
	}
}

// appStack is the public handler as serve wires it, over a fresh migrated
// database reached as the application role, with a settable clock.
type appStack struct {
	stack
	clock *clock
}

func newAppStack(t *testing.T, cfg config.Config) appStack {
	t.Helper()
	_, appURL := testdb.Migrated(t)
	logger, rec := logtest.New(t)
	ctx := observability.WithLogger(t.Context(), logger)
	pool, err := postgres.NewPool(ctx, appURL, postgres.PoolConfig{
		MaxConns: 8, MaxConnLifetime: time.Hour, StatementTimeout: 10 * time.Second, IdleInTransactionTimeout: 10 * time.Second,
	})
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	require.NoError(t, postgres.CheckApplicationRole(ctx, pool), "the stack runs as the application role")

	c := &clock{t: time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)}
	m := observability.NewMetrics()
	p := &pinger{}
	a, err := wireApp(ctx, wiring{pool: pool, health: p, cfg: cfg, reg: m.Registerer(), version: "t", now: c.Now})
	require.NoError(t, err)
	apiHandler, srv, err := newAPI(a.handler, m, cfg.HTTP, logger, "t", a.auth)
	require.NoError(t, err)
	return appStack{
		stack: stack{public: newPublicHandler(apiHandler, srv, m, cfg.HTTP, logger, a.clients), metrics: m, pinger: p, logs: rec},
		clock: c,
	}
}

// call sends a request through the public handler. headers are name, value
// pairs.
func (s stack) call(t *testing.T, method, target, body string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequestWithContext(t.Context(), method, target, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	for i := 0; i+1 < len(headers); i += 2 {
		req.Header.Add(headers[i], headers[i+1])
	}
	rec := httptest.NewRecorder()
	s.public.ServeHTTP(rec, req)
	return rec
}

// sessionCookie returns the session cookie a response sets, or nil.
func sessionCookie(rec *httptest.ResponseRecorder) *http.Cookie {
	for _, c := range rec.Result().Cookies() { //nolint:bodyclose // a recorder's body needs no closing
		if c.Name == api.SessionCookieName {
			return c
		}
	}
	return nil
}

// cookieHeader is the Cookie header that sends c back.
func cookieHeader(c *http.Cookie) string { return c.Name + "=" + c.Value }

// testPassword is the password of every household these tests create.
const testPassword = "correct horse battery"

// createHousehold creates a household for email, in the language of
// acceptLanguage, and returns its first member's session cookie.
func (s appStack) createHousehold(t *testing.T, email, acceptLanguage string) *http.Cookie {
	t.Helper()
	body, err := json.Marshal(map[string]string{"name": "Ada", "email": email, "password": testPassword, "time_zone": "Europe/Paris"})
	require.NoError(t, err)
	rec := s.call(t, http.MethodPost, "/api/v1/households", string(body), "Accept-Language", acceptLanguage)
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	c := sessionCookie(rec)
	require.NotNil(t, c)
	return c
}
