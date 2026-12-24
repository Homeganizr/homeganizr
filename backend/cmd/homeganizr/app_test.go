package main

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/blob/blobtest"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/events/eventstest"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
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

// appConfig is the configuration of an app stack: the defaults, with a setup
// code the tests know.
func appConfig(httpCfg config.HTTPConfig) config.Config {
	return config.Config{
		HTTP:     httpCfg,
		Database: config.DatabaseConfig{SlowQueryThreshold: time.Hour},
		Session:  config.SessionConfig{CookieSecure: true},
		Setup:    config.SetupConfig{Code: testSetupCode},
		Preview:  config.PreviewConfig{RatePerMinute: 600, Burst: 100},
		Places:   config.PlacesConfig{WriteRatePerMinute: 6000, WriteBurst: 1000},
		Pictures: config.PicturesConfig{MaxPerHousehold: 5000, UploadRatePerMinute: 6000, UploadBurst: 1000},
		Tasks:    config.TasksConfig{WriteRatePerMinute: 6000, WriteBurst: 1000, UndoWindow: service.DefaultUndoWindow, RollForwardInterval: time.Minute},
		Invites: config.InvitesConfig{
			Lifetime: 7 * 24 * time.Hour, HouseholdMailLimit: 20,
			HouseholdDailyMailLimit: service.DefaultHouseholdDailyMailLimit,
		},
		PasswordResets: config.PasswordResetsConfig{
			Lifetime: service.DefaultPasswordResetLifetime, RequestLimit: service.DefaultPasswordResetRequestLimit,
			RequestNetworkLimit: service.DefaultPasswordResetRequestNetworkLimit, RecipientLimit: service.DefaultPasswordResetRecipientLimit,
		},
		AgentTokens: config.AgentTokensConfig{
			FailureLimit: service.DefaultAgentTokenFailureLimit, FailureNetworkLimit: service.DefaultAgentTokenFailureNetworkLimit,
			WriteRatePerMinute: 6000, WriteBurst: 1000, CreationLimit: service.DefaultAgentTokenCreationLimit,
		},
		Passwords: config.PasswordsConfig{MaxConcurrent: 4, MaxWaiting: service.DefaultMaxWaiting, MaxPerAddress: service.DefaultMaxPerClient},
		SignIn: config.SignInConfig{
			EmailLimit: service.DefaultEmailLimit, EmailWindow: service.DefaultEmailWindow, NetworkLimit: service.DefaultNetworkLimit,
		},
		Counters: config.CountersConfig{MaxRows: service.DefaultMaxCounterRows},
		Sweep:    config.SweepConfig{Interval: time.Hour},
		Live:     config.LiveConfig{PingInterval: 30 * time.Second, SessionCheckInterval: time.Minute, MaxConnectionsPerMember: 10, MaxConnections: 10000},
	}
}

// appStack is the public handler as serve wires it, over a fresh migrated
// database reached as the application role, with a settable clock.
type appStack struct {
	stack
	clock   *clock
	mailbox capturedMail
	// superuser is a pool of the bootstrap superuser, which skips row-level
	// security and so sees every row, for seeding and checking what the app
	// wrote. It is not the migration role: that one is a plain owner, bound
	// by the policies (testdb).
	superuser *pgxpool.Pool
	pool      *pgxpool.Pool
	hub       *events.Hub
	// sweeper is the sweep serve runs on a ticker; tests call it directly.
	sweeper service.Sweeper
	// rollForwarder is the roll-forward job serve runs on a ticker; tests
	// call it directly (rollForward).
	rollForwarder service.RollForwarder
	// pictureEraser is the job that erases the files of the pictures that are
	// gone, which serve runs on a ticker; tests call it directly.
	pictureEraser service.PictureEraser
	uploads       *service.UploadGate
	// logger is the stack's logger, whose lines logs records.
	logger *slog.Logger
	// cookieName is the session cookie's name for the configuration.
	cookieName string
	// passwords is the app's hasher, whose queue a test may fill itself.
	passwords *service.Passwords
	// stopHub stops the live hub, as a shutdown does, and waits for it.
	stopHub func()
	// stopMail stops the mail workers, as a shutdown does, and waits for them.
	stopMail func()
	// mailIdle reports that the mail workers have no delivery left to make:
	// none holds a place in their queues, or they have stopped.
	mailIdle func() bool
	// publicWith builds the public handler of this same app with the HTTP
	// settings given (the request timeout is part of it), so that a test
	// can set up under normal settings and put the part it tests under
	// others.
	publicWith func(config.HTTPConfig) http.Handler
	// liveChecks runs the live connections' session checks: they run
	// when a test ticks them, not on real time.
	liveChecks *eventstest.Ticks
	// livePings pings the live connections: when a test ticks them, not on
	// real time.
	livePings *eventstest.Ticks
	// otherInstance wires another instance of the app over the same
	// database and clock, and returns its roll-forward job: what a second
	// server would run.
	otherInstance func(t *testing.T) service.RollForwarder
}

// cheapHashing hashes passwords with tiny argon2id parameters, so that the
// app stack's tests check their rule and not the machine's speed under a
// request deadline. TestTheProductionHashingParameters runs the real ones.
func cheapHashing(maxConcurrent, maxWaiting, maxPerClient int) service.PasswordConfig {
	cfg := service.DefaultPasswordConfig(maxConcurrent, maxWaiting, maxPerClient)
	cfg.MemoryKiB, cfg.Iterations = 64, 1
	return cfg
}

// stackOption changes how one app stack is wired, for a test that puts a
// pause or a fault between the app and its storage. It is per stack, never
// shared state: the tests run in parallel.
type stackOption func(*wiring)

// newAppStack is the app stack with cheap password hashing.
func newAppStack(t *testing.T, cfg config.Config, opts ...stackOption) appStack {
	t.Helper()
	return newAppStackHashing(t, cfg, cheapHashing, opts...)
}

// newAppStackHashing is the app stack, hashing passwords with hashing.
func newAppStackHashing(t *testing.T, cfg config.Config, hashing func(int, int, int) service.PasswordConfig, opts ...stackOption) appStack {
	t.Helper()
	return newAppStackWithSender(t, cfg, hashing, make(capturedMail, 16), opts...)
}

func newAppStackWithSender(t *testing.T, cfg config.Config, hashing func(int, int, int) service.PasswordConfig, mailbox capturedMail, opts ...stackOption) appStack {
	t.Helper()
	return newAppStackSending(t, cfg, hashing, mailbox, mailbox, opts...)
}

// newAppStackSending is the app stack whose mail workers send through
// sender; mailbox is what the stack's tests read (sender may deliver to it).
func newAppStackSending(t *testing.T, cfg config.Config, hashing func(int, int, int) service.PasswordConfig, mailbox capturedMail, sender service.MailSender, opts ...stackOption) appStack {
	t.Helper()
	ownerURL, appURL := testdb.Migrated(t)
	logger, rec := logtest.New(t)
	ctx := observability.WithLogger(t.Context(), logger)
	// Eight connections, unless the configuration names a size.
	maxConns := int32(8)
	if cfg.Database.MaxConns > 0 {
		maxConns = int32(cfg.Database.MaxConns) //nolint:gosec // a test's small pool size
	}
	pool, err := postgres.NewPool(ctx, appURL, postgres.PoolConfig{
		MaxConns: maxConns, MaxConnLifetime: time.Hour, StatementTimeout: 10 * time.Second, IdleInTransactionTimeout: 10 * time.Second,
	})
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	require.NoError(t, postgres.CheckApplicationRole(ctx, pool), "the stack runs as the application role")
	// Four connections: a test may hold two rows and still look around.
	superuser, err := postgres.NewPool(ctx, testdb.SuperuserURL(t, ownerURL), postgres.PoolConfig{
		MaxConns: 4, MaxConnLifetime: time.Hour, StatementTimeout: 10 * time.Second, IdleInTransactionTimeout: 10 * time.Second,
	})
	require.NoError(t, err)
	t.Cleanup(superuser.Close)

	c := &clock{t: time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)}
	m := observability.NewMetrics()
	p := &pinger{}
	checks, pings := eventstest.NewTicks(), eventstest.NewTicks()
	wired := wiring{
		pool: pool, health: p, cfg: cfg, reg: m.Registerer(), version: "t", now: c.Now, hashing: hashing,
		liveChecks: checks.Ticker, livePings: pings.Ticker,
		mailSender: sender, publicOrigin: "https://web.example.test",
		pictures: blobtest.Disk(t),
	}
	for _, opt := range opts {
		opt(&wired)
	}
	a, err := wireApp(ctx, wired)
	require.NoError(t, err)
	require.NoError(t, a.setup.Announce(ctx))
	mailCtx, stopMail := context.WithCancel(ctx)
	mailDone := make(chan struct{})
	go func() {
		defer close(mailDone)
		a.runMail(mailCtx)
	}()
	var stopMailOnce sync.Once
	stopMailWorker := func() {
		stopMailOnce.Do(func() {
			stopMail()
			<-mailDone
		})
	}
	t.Cleanup(stopMailWorker)
	apiHandler, srv, err := newAPI(a.handler, m, cfg.HTTP, logger, "t", a.auth)
	require.NoError(t, err)
	// The live hub runs as in serve; stopped before the pool closes.
	hubCtx, cancelHub := context.WithCancel(ctx)
	hubDone := make(chan struct{})
	go func() {
		defer close(hubDone)
		a.hub.Run(hubCtx)
	}()
	stopHub := func() {
		cancelHub()
		<-hubDone
	}
	t.Cleanup(stopHub)
	cookieName := api.SessionCookieName
	if !cfg.Session.CookieSecure {
		cookieName = api.InsecureSessionCookieName
	}
	return appStack{
		stack:         stack{public: newPublicHandler(apiHandler, srv, m, cfg.HTTP, logger, a.clients, nil), metrics: m, pinger: p, logs: rec},
		clock:         c,
		superuser:     superuser,
		pool:          pool,
		hub:           a.hub,
		sweeper:       a.sweeper,
		rollForwarder: a.rollForwarder,
		pictureEraser: a.pictureEraser,
		uploads:       a.uploads,
		logger:        logger,
		cookieName:    cookieName,
		passwords:     a.passwords,
		stopHub:       stopHub,
		stopMail:      stopMailWorker,
		mailIdle: func() bool {
			select {
			case <-mailDone:
				return true
			default:
				return a.inviteMail.Pending()+a.resetMail.Pending() == 0
			}
		},
		publicWith: func(h config.HTTPConfig) http.Handler {
			return newPublicHandler(apiHandler, srv, m, h, logger, a.clients, nil)
		},
		liveChecks: checks,
		livePings:  pings,
		mailbox:    mailbox,
		otherInstance: func(t *testing.T) service.RollForwarder {
			t.Helper()
			other, err := wireApp(ctx, wiring{
				pool: pool, health: &pinger{}, cfg: cfg, reg: observability.NewMetrics().Registerer(), version: "t", now: c.Now, hashing: hashing,
				liveChecks: eventstest.NewTicks().Ticker, livePings: eventstest.NewTicks().Ticker,
				mailSender: sender, publicOrigin: "https://web.example.test",
			})
			require.NoError(t, err)
			return other.rollForwarder
		},
	}
}

// call sends a request through the public handler. headers are name, value
// pairs.
func (s stack) call(t *testing.T, method, target, body string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	return s.callContext(t, t.Context(), method, target, body, headers...)
}

// callContext is call with the request's context.
func (s stack) callContext(t *testing.T, ctx context.Context, method, target, body string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequestWithContext(ctx, method, target, strings.NewReader(body))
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

// sessionCookie returns the session cookie a response sets, under either
// name, or nil.
func sessionCookie(rec *httptest.ResponseRecorder) *http.Cookie {
	for _, c := range rec.Result().Cookies() { //nolint:bodyclose // a recorder's body needs no closing
		if c.Name == api.SessionCookieName || c.Name == api.InsecureSessionCookieName {
			return c
		}
	}
	return nil
}

// deviceCookie is the cookie that remembers the browser's devices, which the
// response sets, or nil.
func deviceCookie(rec *httptest.ResponseRecorder) *http.Cookie {
	for _, c := range rec.Result().Cookies() { //nolint:bodyclose // a recorder's body needs no closing
		if c.Name == api.DevicesCookieName || c.Name == api.InsecureDevicesCookieName {
			return c
		}
	}
	return nil
}

// rows counts the rows of a table, as the migration role, which sees them
// all.
func (s appStack) rows(t *testing.T, table string) int {
	t.Helper()
	var n int
	require.NoError(t, s.superuser.QueryRow(t.Context(), "SELECT count(*) FROM "+table).Scan(&n))
	return n
}

// householdID is the server's household.
func (s appStack) householdID(t *testing.T) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	require.NoError(t, s.superuser.QueryRow(t.Context(), "SELECT id FROM households").Scan(&id))
	return id
}

// cookieHeader is the Cookie header that sends c back.
func cookieHeader(c *http.Cookie) string { return c.Name + "=" + c.Value }

// The credentials these tests set a server up with.
const (
	testPassword  = "correct horse battery"
	testSetupCode = "test-setup-code"
)

// createHousehold sets the server up for email, whose member reads language,
// and returns the owner's session cookie. Anyone else joins by invite
// (inviteMember).
func (s appStack) createHousehold(t *testing.T, email, language string) *http.Cookie {
	t.Helper()
	c := sessionCookie(s.setUp(t, "Ada", email, testPassword, "Europe/Paris", language))
	require.NotNil(t, c)
	return c
}

const setupPath = "/api/v1/setup"

// setUp is the server's first run.
func (s appStack) setUp(t *testing.T, name, email, password, zone, language string) *httptest.ResponseRecorder {
	t.Helper()
	rec := s.call(t, http.MethodPost, setupPath, setupBody(t, testSetupCode, name, email, password, zone, language))
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	return rec
}

func setupBody(t *testing.T, code, name, email, password, zone, language string) string {
	t.Helper()
	b, err := json.Marshal(map[string]string{
		"code": code, "name": name, "email": email, "password": password, "time_zone": zone, "language": language,
	})
	require.NoError(t, err)
	return string(b)
}

// capturedMail is a mail server whose messages the test receives.
type capturedMail chan mail.Message

func (m capturedMail) Send(ctx context.Context, message mail.Message) error {
	select {
	case m <- message:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (m capturedMail) receive(t *testing.T) mail.Message {
	t.Helper()
	select {
	case message := <-m:
		return message
	case <-time.After(5 * time.Second):
		t.Fatal("no mail worker sent an email")
		return mail.Message{}
	}
}

// linkBody is the body that uses an emailed link: an invite's or a password
// reset's.
func linkBody(t *testing.T, token, password string) string {
	t.Helper()
	body, err := json.Marshal(map[string]string{"token": token, "password": password})
	require.NoError(t, err)
	return string(body)
}
