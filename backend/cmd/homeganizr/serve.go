package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"sync"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/spf13/cobra"

	"github.com/homeganizr/homeganizr/backend/internal/agentsetup"
	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/blob"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/mcp"
	"github.com/homeganizr/homeganizr/backend/internal/oauthclient"
	"github.com/homeganizr/homeganizr/backend/internal/oauthweb"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/cache"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/store/querylog"
	"github.com/homeganizr/homeganizr/backend/internal/store/querymetrics"
	"github.com/homeganizr/homeganizr/backend/internal/store/valkey"
	"github.com/homeganizr/homeganizr/backend/internal/webui"
)

const keyLayers = "layers"

// demoConnectionsPerClient is how many live connections one client address may
// hold on a public demo, whose visitors share those of one or two members.
const demoConnectionsPerClient = 20

func newServeCmd(version string, level *slog.LevelVar) *cobra.Command {
	return &cobra.Command{
		Use:   "serve",
		Short: "Run the HTTP server",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			cfg, err := loadConfig(cmd, level, config.Config.ValidateServe)
			if err != nil {
				return err
			}
			return serve(cmd.Context(), cfg, version)
		},
	}
}

func serve(ctx context.Context, cfg config.Config, version string) error {
	log := observability.FromContext(ctx)
	log.LogAttrs(ctx, slog.LevelInfo, "starting", slog.String(observability.KeyVersion, version))

	sender, err := mailSender(cfg)
	if err != nil {
		return err
	}
	origin, err := cfg.PublicOrigin()
	if err != nil {
		return err
	}

	pool, err := openPool(ctx, cfg)
	if err != nil {
		return err
	}
	// Closed after the servers have drained (below), or here on a failed start.
	poolOpen := true
	defer func() {
		if poolOpen {
			postgres.ClosePool(ctx, pool)
		}
	}()

	if !cfg.Session.CookieSecure {
		// For plain-HTTP development only: the cookie then travels over
		// HTTP, without the __Host- prefix that stops a sibling site from
		// setting it.
		log.LogAttrs(ctx, slog.LevelWarn, "session cookie is not secure: serve the app over HTTPS and keep session.cookie-secure on outside development")
	}

	pictures, err := openPictures(ctx, cfg.Pictures)
	if err != nil {
		return err
	}
	limits, closeLimits := openLimits(ctx, string(cfg.ValkeyURL))
	defer closeLimits()

	metrics := observability.NewMetrics()
	observability.RegisterDBPoolMetrics(metrics.Registerer(), pool)
	mailCtx, stopMail := context.WithCancel(ctx)
	defer stopMail()
	app, err := wireApp(mailCtx, wiring{
		pool: pool, health: postgres.NewHealthRepository(pool), pictures: pictures, cfg: cfg,
		reg: metrics.Registerer(), version: version, now: time.Now,
		hashing: service.DefaultPasswordConfig, mailSender: sender, publicOrigin: origin, limits: limits,
	})
	if err != nil {
		return err
	}
	if err := prepareDemo(ctx, app, pool); err != nil {
		return err
	}
	if err := app.setup.Announce(ctx); err != nil {
		return fmt.Errorf("look for the household: %w", err)
	}
	apiHandler, mcpServer, err := newAPI(app.handler, metrics, cfg.HTTP, log, version, app.auth)
	if err != nil {
		return err
	}
	web, err := webui.Embedded(http.HandlerFunc(api.NotFound))
	switch {
	case errors.Is(err, webui.ErrNoIndex):
		// A binary built without the web app (go build in a checkout that
		// never ran mise run build:web): the API alone.
		log.LogAttrs(ctx, slog.LevelInfo, "no web app is built in: serving the API only")
	case err != nil:
		return err
	default:
		log.LogAttrs(ctx, slog.LevelInfo, "serving the web app built into the binary")
	}
	public := newPublicHandler(apiHandler, mcpServer, metrics, cfg.HTTP, log, app.clients, app.oauth, agentsetup.New(origin, version, setupPageKind(cfg.Demo)), web)

	var lc net.ListenConfig
	publicLn, err := lc.Listen(ctx, "tcp", cfg.Addr)
	if err != nil {
		return fmt.Errorf("listen on %s: %w", cfg.Addr, err)
	}
	log.LogAttrs(ctx, slog.LevelInfo, "listener bound", slog.String(observability.KeyServer, serverAPI), slog.String(observability.KeyAddr, publicLn.Addr().String()))
	metricsLn, err := lc.Listen(ctx, "tcp", cfg.Metrics.Addr)
	if err != nil {
		return errors.Join(fmt.Errorf("listen on %s: %w", cfg.Metrics.Addr, err), publicLn.Close())
	}
	log.LogAttrs(ctx, slog.LevelInfo, "listener bound", slog.String(observability.KeyServer, serverMetrics), slog.String(observability.KeyAddr, metricsLn.Addr().String()))
	log.LogAttrs(ctx, slog.LevelInfo, "ready", slog.String(observability.KeyVersion, version))

	// Each job's goroutine is guarded, so that a panic never prints its value
	// or ends the process. The jobs that loop also recover within one turn
	// of the loop, so that later turns still run.
	// The sweep of expired sessions runs beside the
	// servers, from now until they have stopped.
	sweepCtx, stopSweep := context.WithCancel(ctx)
	swept := make(chan struct{})
	go func() {
		defer close(swept)
		observability.Guard(sweepCtx, func() { app.sweeper.Run(sweepCtx) })
	}()
	// So does the job that brings tasks up to date as days turn: once now,
	// then on its interval.
	rollCtx, stopRoll := context.WithCancel(ctx)
	rolled := make(chan struct{})
	go func() {
		defer close(rolled)
		observability.Guard(rollCtx, func() { app.rollForwarder.Run(rollCtx) })
	}()
	// And the one that erases the files of the pictures that are gone.
	eraseCtx, stopErase := context.WithCancel(ctx)
	erased := make(chan struct{})
	go func() {
		defer close(erased)
		observability.Guard(eraseCtx, func() { app.pictureEraser.Run(eraseCtx) })
	}()
	// And, on a demo server, the one that puts the demo back to how it began.
	demoCtx, stopDemo := context.WithCancel(ctx)
	demoDone := make(chan struct{})
	go func() {
		defer close(demoDone)
		if app.demo != nil {
			observability.Guard(demoCtx, func() { app.demo.Run(demoCtx) })
		}
	}()
	// The live hub too. A signal cancels ctx, so its connections are closed
	// ("going away") while the servers drain: a hijacked connection is not
	// in-flight work net/http waits for.
	hubCtx, stopHub := context.WithCancel(ctx)
	hubDone := make(chan struct{})
	go func() {
		defer close(hubDone)
		observability.Guard(hubCtx, func() { app.hub.Run(hubCtx) })
	}()
	mailDone := make(chan struct{})
	go func() {
		defer close(mailDone)
		observability.Guard(mailCtx, func() { app.runMail(mailCtx) })
	}()
	err = runServers(ctx, cfg.HTTP.ShutdownTimeout,
		boundServer{name: serverAPI, srv: newServer(ctx, public, cfg.HTTP), ln: publicLn},
		boundServer{name: serverMetrics, srv: newMetricsServer(ctx, metrics, cfg.HTTP), ln: metricsLn},
	)
	// The job publishes to the hub and reads the database: stopped first. A
	// run in progress stops at its next query. A job that does not stop
	// within the shutdown timeout is left behind (logged at Error), so that
	// it cannot hang the process.
	stopRoll()
	waitForRollForward(ctx, log, rolled, cfg.HTTP.ShutdownTimeout)
	stopErase()
	<-erased
	stopDemo()
	<-demoDone
	// Connections still check their sessions in the database: closed before
	// the pool.
	stopMail()
	<-mailDone
	stopHub()
	<-hubDone
	stopSweep()
	<-swept
	postgres.ClosePool(ctx, pool)
	poolOpen = false
	if err != nil {
		return err
	}
	log.LogAttrs(ctx, slog.LevelInfo, "shutdown complete")
	return nil
}

// openPool connects to the database as the application role, and refuses a
// PostgreSQL that is too old and a role that can change the schema.
func openPool(ctx context.Context, cfg config.Config) (*pgxpool.Pool, error) {
	pool, err := postgres.NewPool(ctx, string(cfg.DatabaseURL), postgres.PoolConfig{
		MaxConns:                 int32(cfg.Database.MaxConns), //nolint:gosec // validated positive, set by the operator
		MaxConnLifetime:          cfg.Database.MaxConnLifetime,
		StatementTimeout:         cfg.Database.StatementTimeout,
		IdleInTransactionTimeout: cfg.Database.IdleInTransactionTimeout,
	})
	if err != nil {
		return nil, fmt.Errorf("database: %w", err)
	}
	if err := postgres.CheckServerVersion(ctx, pool); err != nil {
		postgres.ClosePool(ctx, pool)
		return nil, err
	}
	if err := postgres.CheckApplicationRole(ctx, pool); err != nil {
		postgres.ClosePool(ctx, pool)
		return nil, err
	}
	return pool, nil
}

// mailSender delivers the emails, or drops them on a demo server.
func mailSender(cfg config.Config) (service.MailSender, error) {
	if cfg.Demo.On() {
		return mail.Dropped{}, nil
	}
	return cfg.SMTP.Sender()
}

// prepareDemo puts the demo of a demo server to how it began, before anything
// is served. A demo refuses the household of a normal server, and a normal
// server the one of a demo: neither starts.
func prepareDemo(ctx context.Context, app app, pool *pgxpool.Pool) error {
	if app.demo == nil {
		return service.CheckNoDemo(ctx, postgres.NewTransactor(pool), postgres.NewDemoRepository())
	}
	if err := app.demo.Start(ctx); err != nil {
		return fmt.Errorf("start the demo: %w", err)
	}
	return nil
}

func setupPageKind(cfg config.DemoConfig) agentsetup.Kind {
	switch {
	case cfg.Public():
		return agentsetup.PublicDemo
	case cfg.On():
		return agentsetup.Demo
	default:
		return agentsetup.Normal
	}
}

// openPictures opens the picture storage and checks it. A folder that cannot be
// written, a refused key or a bucket anyone can read stops the start: the
// operator has to act. An object store that does not answer does not: the app
// is worth having without its pictures. Nothing is written to it before the
// check has passed (blob.Checked).
func openPictures(ctx context.Context, cfg config.PicturesConfig) (blob.Store, error) {
	log := observability.FromContext(ctx)
	store, err := cfg.Store()
	if err != nil {
		return nil, err
	}
	pictures := blob.NewChecked(store)
	if cfg.PlainEndpoint() {
		log.LogAttrs(ctx, slog.LevelWarn, "pictures travel to the object store without encryption: use an https address outside a private network")
	}
	switch err := pictures.Check(ctx); {
	case errors.Is(err, blob.ErrPublic), errors.Is(err, blob.ErrUnusable):
		return nil, err
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "the picture storage does not answer: pictures cannot be shown or added until it does", observability.Err(err))
	}
	log.LogAttrs(ctx, slog.LevelInfo, "picture storage opened", slog.String(keyStorage, cfg.Storage))
	return pictures, nil
}

// openLimits opens where the counts of the sign-in and mail limits are kept:
// the Valkey at url, or nil for the server's memory. Nothing about Valkey stops
// the start: the server limits the same without it, and only forgets its
// counts at a restart.
func openLimits(ctx context.Context, url string) (limits store.LimitStore, closeIt func()) {
	log := observability.FromContext(ctx)
	if url == "" {
		log.LogAttrs(ctx, slog.LevelInfo, "the sign-in and mail limits are counted in memory, and a restart forgets them: set valkey-url (HOMEGANIZR_VALKEY_URL) to keep them in Valkey")
		return nil, func() {}
	}
	kept, err := valkey.Open(ctx, url, valkey.Options{})
	if err != nil {
		log.LogAttrs(ctx, slog.LevelWarn, "valkey-url (HOMEGANIZR_VALKEY_URL) cannot be used: the sign-in and mail limits are counted in memory, and a restart forgets them", observability.Err(err))
		return nil, func() {}
	}
	return kept, kept.Close
}

// keyStorage is where pictures are kept: disk or s3.
const keyStorage = "storage"

// Layer names, as the "repository chain wired" line lists them.
const (
	layerStorage      = "postgres"
	layerQueryLog     = "query_log"
	layerQueryMetrics = "query_metrics"
	layerCache        = "cache"
)

// app is what serve builds from the configuration: the handler, how
// requests are identified, and how their client address is found.
type app struct {
	handler *handler.Handler
	auth    apiAuth
	// oauth connects assistants: the page a member approves on, and the
	// endpoints beside it.
	oauth   *oauthweb.Server
	clients *clientaddr.Resolver
	sweeper service.Sweeper
	// rollForwarder brings tasks up to date as days turn; its Run must run
	// beside the servers.
	rollForwarder service.RollForwarder
	// pictureEraser erases the files of the pictures that are gone; its Run
	// must run beside the servers.
	pictureEraser service.PictureEraser
	// setup is the first run, which serve announces in the log.
	setup *service.Setup
	// resetMail and inviteMail are the delivery queues of the emails
	// (runMail).
	resetMail, inviteMail *service.MailQueue
	// passwords is the hasher and its queue.
	passwords *service.Passwords
	// hub holds the live connections; its Run must run beside the servers.
	hub *events.Hub
	// demo resets the household of a demo server; its Run must run beside the
	// servers. Nil on a normal one.
	demo *service.Demo
}

// runMail delivers the queued emails until ctx is cancelled, and returns once
// both queues are empty.
func (a app) runMail(ctx context.Context) {
	var queues sync.WaitGroup
	for _, q := range []*service.MailQueue{a.resetMail, a.inviteMail} {
		queues.Go(func() { observability.Guard(ctx, func() { q.Run(ctx) }) })
	}
	queues.Wait()
}

// wiring is what wireApp builds from.
type wiring struct {
	pool   *pgxpool.Pool
	health store.HealthRepository // the health check's storage
	// pictures holds the picture files.
	pictures blob.Store
	cfg      config.Config
	reg      prometheus.Registerer
	version  string
	now      func() time.Time
	// hashing is how passwords are hashed, given the queue's bounds:
	// service.DefaultPasswordConfig in serve, a cheaper one in most tests.
	hashing func(maxConcurrent, maxWaiting, maxPerClient int) service.PasswordConfig
	// liveChecks starts the tickers of the live connections' session
	// checks: nil (real time) in serve; tests tick them themselves.
	liveChecks events.TickerFunc
	// livePings starts the tickers of the live connections' pings: nil
	// (real time) in serve; tests tick them themselves.
	livePings    events.TickerFunc
	mailSender   service.MailSender
	publicOrigin string
	// limits keeps the counts of the sign-in and mail limits; nil: in memory.
	limits store.LimitStore
	// assistants reads the descriptions of assistants from the web: nil in
	// serve; a test answers without a network.
	assistants service.ClientReader
	// wrapDevices wraps the devices' storage: nil in serve; a test puts a
	// fault or a pause between two of the service's statements.
	wrapDevices func(store.DeviceRepository) store.DeviceRepository
	// wrapInvites wraps the invites' storage: nil in serve; a test makes a
	// statement fail.
	wrapInvites func(store.InviteRepository) store.InviteRepository
	// wrapLive wraps what the handler reserves live connections with: nil
	// in serve; a test acts between the reservation and the upgrade.
	wrapLive func(handler.Live) handler.Live
}

// wireApp builds the repositories, the services and the handler.
func wireApp(ctx context.Context, w wiring) (app, error) {
	pool, cfg, now := w.pool, w.cfg, w.now
	trusted, err := clientaddr.ParseTrusted(cfg.HTTP.TrustedProxies)
	if err != nil {
		return app{}, err
	}
	passwords, err := service.NewPasswords(ctx, w.hashing(cfg.Passwords.MaxConcurrent, cfg.Passwords.MaxWaiting, cfg.Passwords.MaxPerAddress))
	if err != nil {
		return app{}, err
	}
	c := newChain(cfg, w.reg)
	health := wire(c, w.health,
		func(r store.HealthRepository, l querylog.QueryLog) store.HealthRepository {
			return querylog.NewHealthRepository(r, l)
		},
		func(r store.HealthRepository, g prometheus.Registerer) store.HealthRepository {
			return querymetrics.NewHealthRepository(r, g)
		},
		func(r store.HealthRepository) store.HealthRepository { return cache.NewHealthRepository(r) })
	households := wire(c, store.HouseholdRepository(postgres.NewHouseholdRepository()),
		func(r store.HouseholdRepository, l querylog.QueryLog) store.HouseholdRepository {
			return querylog.NewHouseholdRepository(r, l)
		},
		func(r store.HouseholdRepository, g prometheus.Registerer) store.HouseholdRepository {
			return querymetrics.NewHouseholdRepository(r, g)
		},
		func(r store.HouseholdRepository) store.HouseholdRepository {
			return cache.NewHouseholdRepository(r)
		})
	members := wire(c, store.MemberRepository(postgres.NewMemberRepository()),
		func(r store.MemberRepository, l querylog.QueryLog) store.MemberRepository {
			return querylog.NewMemberRepository(r, l)
		},
		func(r store.MemberRepository, g prometheus.Registerer) store.MemberRepository {
			return querymetrics.NewMemberRepository(r, g)
		},
		func(r store.MemberRepository) store.MemberRepository { return cache.NewMemberRepository(r) })
	places := wire(c, store.PlaceRepository(postgres.NewPlaceRepository()),
		func(r store.PlaceRepository, l querylog.QueryLog) store.PlaceRepository {
			return querylog.NewPlaceRepository(r, l)
		},
		func(r store.PlaceRepository, g prometheus.Registerer) store.PlaceRepository {
			return querymetrics.NewPlaceRepository(r, g)
		},
		func(r store.PlaceRepository) store.PlaceRepository { return cache.NewPlaceRepository(r) })
	items := wire(c, store.ItemRepository(postgres.NewItemRepository()),
		func(r store.ItemRepository, l querylog.QueryLog) store.ItemRepository {
			return querylog.NewItemRepository(r, l)
		},
		func(r store.ItemRepository, g prometheus.Registerer) store.ItemRepository {
			return querymetrics.NewItemRepository(r, g)
		},
		func(r store.ItemRepository) store.ItemRepository { return cache.NewItemRepository(r) })
	pictures := wire(c, store.PictureRepository(postgres.NewPictureRepository()),
		func(r store.PictureRepository, l querylog.QueryLog) store.PictureRepository {
			return querylog.NewPictureRepository(r, l)
		},
		func(r store.PictureRepository, g prometheus.Registerer) store.PictureRepository {
			return querymetrics.NewPictureRepository(r, g)
		},
		func(r store.PictureRepository) store.PictureRepository { return cache.NewPictureRepository(r) })
	pictureErasures := wire(c, store.PictureErasureRepository(postgres.NewPictureErasureRepository()),
		func(r store.PictureErasureRepository, l querylog.QueryLog) store.PictureErasureRepository {
			return querylog.NewPictureErasureRepository(r, l)
		},
		func(r store.PictureErasureRepository, g prometheus.Registerer) store.PictureErasureRepository {
			return querymetrics.NewPictureErasureRepository(r, g)
		},
		func(r store.PictureErasureRepository) store.PictureErasureRepository {
			return cache.NewPictureErasureRepository(r)
		})
	tasks := wire(c, store.TaskRepository(postgres.NewTaskRepository()),
		func(r store.TaskRepository, l querylog.QueryLog) store.TaskRepository {
			return querylog.NewTaskRepository(r, l)
		},
		func(r store.TaskRepository, g prometheus.Registerer) store.TaskRepository {
			return querymetrics.NewTaskRepository(r, g)
		},
		func(r store.TaskRepository) store.TaskRepository { return cache.NewTaskRepository(r) })
	occurrences := wire(c, store.OccurrenceRepository(postgres.NewOccurrenceRepository()),
		func(r store.OccurrenceRepository, l querylog.QueryLog) store.OccurrenceRepository {
			return querylog.NewOccurrenceRepository(r, l)
		},
		func(r store.OccurrenceRepository, g prometheus.Registerer) store.OccurrenceRepository {
			return querymetrics.NewOccurrenceRepository(r, g)
		},
		func(r store.OccurrenceRepository) store.OccurrenceRepository {
			return cache.NewOccurrenceRepository(r)
		})
	credentials := wire(c, store.CredentialRepository(postgres.NewCredentialRepository()),
		func(r store.CredentialRepository, l querylog.QueryLog) store.CredentialRepository {
			return querylog.NewCredentialRepository(r, l)
		},
		func(r store.CredentialRepository, g prometheus.Registerer) store.CredentialRepository {
			return querymetrics.NewCredentialRepository(r, g)
		},
		func(r store.CredentialRepository) store.CredentialRepository {
			return cache.NewCredentialRepository(r)
		})
	sessions := wire(c, store.SessionRepository(postgres.NewSessionRepository()),
		func(r store.SessionRepository, l querylog.QueryLog) store.SessionRepository {
			return querylog.NewSessionRepository(r, l)
		},
		func(r store.SessionRepository, g prometheus.Registerer) store.SessionRepository {
			return querymetrics.NewSessionRepository(r, g)
		},
		func(r store.SessionRepository) store.SessionRepository {
			return cache.NewSessionRepository(r)
		})
	devices := wire(c, store.DeviceRepository(postgres.NewDeviceRepository()),
		func(r store.DeviceRepository, l querylog.QueryLog) store.DeviceRepository {
			return querylog.NewDeviceRepository(r, l)
		},
		func(r store.DeviceRepository, g prometheus.Registerer) store.DeviceRepository {
			return querymetrics.NewDeviceRepository(r, g)
		},
		func(r store.DeviceRepository) store.DeviceRepository {
			return cache.NewDeviceRepository(r)
		})
	if w.wrapDevices != nil {
		devices = w.wrapDevices(devices)
	}
	invites := wire(c, store.InviteRepository(postgres.NewInviteRepository()),
		func(r store.InviteRepository, l querylog.QueryLog) store.InviteRepository {
			return querylog.NewInviteRepository(r, l)
		},
		func(r store.InviteRepository, g prometheus.Registerer) store.InviteRepository {
			return querymetrics.NewInviteRepository(r, g)
		},
		func(r store.InviteRepository) store.InviteRepository { return cache.NewInviteRepository(r) })
	if w.wrapInvites != nil {
		invites = w.wrapInvites(invites)
	}
	passwordResets := wire(c, store.PasswordResetRepository(postgres.NewPasswordResetRepository()),
		func(r store.PasswordResetRepository, l querylog.QueryLog) store.PasswordResetRepository {
			return querylog.NewPasswordResetRepository(r, l)
		},
		func(r store.PasswordResetRepository, g prometheus.Registerer) store.PasswordResetRepository {
			return querymetrics.NewPasswordResetRepository(r, g)
		},
		func(r store.PasswordResetRepository) store.PasswordResetRepository {
			return cache.NewPasswordResetRepository(r)
		})
	emailChanges := wire(c, store.EmailChangeRepository(postgres.NewEmailChangeRepository()),
		func(r store.EmailChangeRepository, l querylog.QueryLog) store.EmailChangeRepository {
			return querylog.NewEmailChangeRepository(r, l)
		},
		func(r store.EmailChangeRepository, g prometheus.Registerer) store.EmailChangeRepository {
			return querymetrics.NewEmailChangeRepository(r, g)
		},
		func(r store.EmailChangeRepository) store.EmailChangeRepository {
			return cache.NewEmailChangeRepository(r)
		})
	twoStep := wire(c, store.TwoStepRepository(postgres.NewTwoStepRepository()),
		func(r store.TwoStepRepository, l querylog.QueryLog) store.TwoStepRepository {
			return querylog.NewTwoStepRepository(r, l)
		},
		func(r store.TwoStepRepository, g prometheus.Registerer) store.TwoStepRepository {
			return querymetrics.NewTwoStepRepository(r, g)
		},
		func(r store.TwoStepRepository) store.TwoStepRepository { return cache.NewTwoStepRepository(r) })
	agentTokens := wire(c, store.AgentTokenRepository(postgres.NewAgentTokenRepository()),
		func(r store.AgentTokenRepository, l querylog.QueryLog) store.AgentTokenRepository {
			return querylog.NewAgentTokenRepository(r, l)
		},
		func(r store.AgentTokenRepository, g prometheus.Registerer) store.AgentTokenRepository {
			return querymetrics.NewAgentTokenRepository(r, g)
		},
		func(r store.AgentTokenRepository) store.AgentTokenRepository {
			return cache.NewAgentTokenRepository(r)
		})
	connections := wire(c, store.AgentConnectionRepository(postgres.NewAgentConnectionRepository()),
		func(r store.AgentConnectionRepository, l querylog.QueryLog) store.AgentConnectionRepository {
			return querylog.NewAgentConnectionRepository(r, l)
		},
		func(r store.AgentConnectionRepository, g prometheus.Registerer) store.AgentConnectionRepository {
			return querymetrics.NewAgentConnectionRepository(r, g)
		},
		func(r store.AgentConnectionRepository) store.AgentConnectionRepository {
			return cache.NewAgentConnectionRepository(r)
		})
	demos := wire(c, store.DemoRepository(postgres.NewDemoRepository()),
		func(r store.DemoRepository, l querylog.QueryLog) store.DemoRepository {
			return querylog.NewDemoRepository(r, l)
		},
		func(r store.DemoRepository, g prometheus.Registerer) store.DemoRepository {
			return querymetrics.NewDemoRepository(r, g)
		},
		func(r store.DemoRepository) store.DemoRepository { return cache.NewDemoRepository(r) })
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "repository chain wired", slog.Any(keyLayers, c.layers()))

	tx := postgres.NewTransactor(pool, postgres.WithClock(now))
	// The hub checks sessions through the account service, which publishes
	// to the hub: the checker reaches the service once both exist.
	var accounts *service.AccountService
	maxConnections, perClient := cfg.Live.MaxConnectionsPerMember, 0
	if cfg.Demo.Public() { // all its visitors are the same one or two members
		maxConnections, perClient = max(maxConnections, service.SharedMaxDevices), demoConnectionsPerClient
	}
	hub, err := events.NewHub(events.Config{
		Version:                 w.version,
		MaxConnectionsPerMember: maxConnections,
		MaxConnectionsPerClient: perClient,
		PingInterval:            cfg.Live.PingInterval,
		SessionCheckInterval:    cfg.Live.SessionCheckInterval,
		CheckTicker:             w.liveChecks,
		PingTicker:              w.livePings,
		Now:                     now,
	}, handler.EncodeLive, func(ctx context.Context) error { return accounts.CheckSession(ctx) }, w.reg)
	if err != nil {
		return app{}, err
	}
	accounts = service.NewAccountService(service.AccountDeps{
		Households: households, Members: members, Credentials: credentials,
		Sessions:  sessions,
		Tx:        tx,
		Passwords: passwords, Now: now, Events: hub,
		PasswordResets: passwordResets, EmailChanges: emailChanges, TwoStep: twoStep, Connections: connections,
		Devices: devices, Places: places, Limits: w.limits,
	}, service.AccountConfig{
		EmailLimit:   cfg.SignIn.EmailLimit,
		EmailWindow:  cfg.SignIn.EmailWindow,
		NetworkLimit: cfg.SignIn.NetworkLimit,

		SharedAccounts: cfg.Demo.Public(),
	})
	limiter := func(ratePerMinute, burst int) *service.MemberLimiter {
		l := service.NewMemberLimiter(ratePerMinute, burst, now)
		if cfg.Demo.Public() {
			l.PerClient()
		}
		return l
	}
	schedules := service.NewScheduleService(now, households, tx,
		limiter(cfg.Preview.RatePerMinute, cfg.Preview.Burst)).WithTasks(tasks, occurrences)
	placeService := &service.PlaceService{
		Places: places, Pictures: pictures, Tasks: tasks, Members: members, Tx: tx, Now: now, Events: hub,
		Limiter: limiter(cfg.Places.WriteRatePerMinute, cfg.Places.WriteBurst),
	}
	itemService := &service.ItemService{
		Items: items, Places: places, Pictures: pictures, Members: members, Households: households, Tx: tx, Now: now, Events: hub,
		Limiter:       placeService.Limiter,
		SearchLimiter: limiter(service.SearchRatePerMinute, service.SearchBurst),
		SearchGate:    service.NewSearchGate(),
	}
	pictureService := &service.PictureService{
		Pictures: pictures, Erasures: pictureErasures, Places: places, Items: items, Members: members, Files: w.pictures,
		Tx: tx, Now: now, Events: hub,
		Limiter:       placeService.Limiter,
		UploadLimiter: limiter(cfg.Pictures.UploadRatePerMinute, cfg.Pictures.UploadBurst),
		Gate:          service.NewUploadGate(),
		Max:           cfg.Pictures.MaxPerHousehold,
	}
	taskService := &service.TaskService{
		Tasks: tasks, Occurrences: occurrences, Households: households, Members: members, Tx: tx, Now: now, Events: hub,
		Limiter:    limiter(cfg.Tasks.WriteRatePerMinute, cfg.Tasks.WriteBurst),
		UndoWindow: cfg.Tasks.UndoWindow,
	}
	taskService.Items, itemService.Tasks = itemService, taskService
	householdService := &service.HouseholdService{Tasks: taskService, Members: members}
	memberService := &service.MemberService{Members: members, TwoStep: twoStep, Tx: tx}
	cookie := api.NewSessionCookie(cfg.Session.CookieSecure, service.SessionLifetime)
	resetMail, inviteMail := service.NewMailQueue(ctx, w.mailSender), service.NewMailQueue(ctx, w.mailSender)
	membership := service.NewMembershipService(accounts, inviteMail, w.publicOrigin, invites, tasks, hub, service.MembershipConfig{
		InviteLifetime: cfg.Invites.Lifetime, HouseholdMailLimit: cfg.Invites.HouseholdMailLimit,
		HouseholdDailyMailLimit: cfg.Invites.HouseholdDailyMailLimit,
	})
	resets := service.NewPasswordResetService(accounts, resetMail, w.publicOrigin, passwordResets, service.PasswordResetConfig{
		Lifetime: cfg.PasswordResets.Lifetime, RequestLimit: cfg.PasswordResets.RequestLimit,
		RequestNetworkLimit: cfg.PasswordResets.RequestNetworkLimit, RecipientLimit: cfg.PasswordResets.RecipientLimit,
	})
	deviceService := service.NewDeviceService(accounts, limiter(service.DeviceWriteRatePerMinute, service.DeviceWriteBurst))
	// The link of a change of email lasts as long as a reset link.
	ownAccount := service.NewOwnAccountService(accounts, resetMail, w.publicOrigin, invites, membership, cfg.PasswordResets.Lifetime,
		limiter(service.ProfileWriteRatePerMinute, service.ProfileWriteBurst))
	agents := service.NewAgentService(accounts, agentTokens,
		limiter(cfg.AgentTokens.WriteRatePerMinute, cfg.AgentTokens.WriteBurst),
		service.AgentConfig{
			FailureLimit: cfg.AgentTokens.FailureLimit, FailureNetworkLimit: cfg.AgentTokens.FailureNetworkLimit,
			CreationLimit: cfg.AgentTokens.CreationLimit,
		})
	var clients service.ClientReader = oauthclient.NewFetcher()
	if w.assistants != nil {
		clients = w.assistants
	}
	connect := service.NewConnectService(agents, clients)
	deviceCookie := api.NewDeviceCookie(cfg.Session.CookieSecure)
	oauth := oauthweb.New(oauthweb.Config{
		Origin: w.publicOrigin, Connect: connect, Devices: deviceCookie, SecureCookies: cfg.Session.CookieSecure,
		DocumentationPath: agentsetup.Path, PublicDemo: cfg.Demo.Public(),
	})
	setup := service.NewSetup(accounts, string(cfg.Setup.Code))
	var demo *service.Demo
	if cfg.Demo.On() {
		if demo, err = service.NewDemo(ctx, service.DemoDeps{
			Demo: demos, Members: members, Credentials: credentials, Places: places, Items: items, Tasks: tasks, Occurrences: occurrences,
			Tx: tx, Passwords: passwords, Events: hub, Now: now,
		}, service.DemoConfig{
			Public: cfg.Demo.Public(), ResetInterval: cfg.Demo.ResetInterval,
			OwnerEmail: string(cfg.Demo.OwnerEmail), MemberEmail: string(cfg.Demo.MemberEmail), Password: string(cfg.Demo.Password),
		}); err != nil {
			return app{}, err
		}
	}
	var live handler.Live = hub
	if w.wrapLive != nil {
		live = w.wrapLive(live)
	}
	return app{
		handler: handler.New(service.NewHealthService(health, w.version).WithDemo(demo), schedules, accounts, cookie).
			WithLive(live).WithPlaces(placeService).WithItems(itemService).WithPictures(pictureService).WithTasks(taskService).WithMembers(memberService).
			WithSetup(setup).WithMembership(membership).WithAgents(agents).WithConnections(connect).WithHouseholds(householdService).
			WithPasswordResets(resets).WithDevices(deviceService).WithOwnAccount(ownAccount).
			WithTwoStep(service.NewTwoStepService(accounts)),
		setup: setup, resetMail: resetMail, inviteMail: inviteMail,
		auth: apiAuth{
			authenticator: service.Authenticator{Sessions: accounts, Tokens: agents},
			// The cookie on the app's requests; an access token only on a
			// tool call through the agent endpoint, which its gate accepted.
			carriers: []api.Carrier{cookie, api.AgentTokenCarrier{}},
			policy:   service.AgentPolicy{Agents: agents},
			gate:     api.AgentTokenGate(agents, oauth.Challenge),
			devices:  deviceCookie,

			publicDemo: cfg.Demo.Public(),
		},
		oauth:   oauth,
		clients: clientaddr.New(trusted),
		sweeper: service.Sweeper{Accounts: accounts, Interval: cfg.Sweep.Interval},
		rollForwarder: service.RollForwarder{
			Tasks: taskService, Interval: cfg.Tasks.RollForwardInterval, Metrics: observability.NewRollForwardMetrics(w.reg),
		},
		pictureEraser: service.PictureEraser{
			Erasures: pictureErasures, Tx: tx, Files: w.pictures, Now: now,
			Interval: service.PictureErasureInterval, Metrics: observability.NewPictureErasureMetrics(w.reg),
		},
		passwords: passwords,
		hub:       hub,
		demo:      demo,
	}, nil
}

// apiAuth is how the pipeline identifies requests: the authenticator, and
// the carriers a proof can arrive in, in the order they are read; and how
// the agent endpoint does: its gate (the access token) and its tool policy.
type apiAuth struct {
	authenticator api.Authenticator
	carriers      []api.Carrier
	// policy decides which tools a caller may use; nil allows all.
	policy mcp.ToolPolicy
	// gate authenticates a request to the agent endpoint; nil for none.
	gate func(http.Handler) http.Handler
	// devices is the cookie that remembers a member's devices.
	devices *api.DeviceCookie
	// publicDemo refuses what a public demo does not offer.
	publicDemo bool
}

// chain is the repository layer configuration every repository is wired
// with, from storage up: postgres, query log, then query metrics and cache
// when enabled, then the services. A disabled layer is simply absent. The
// query log is always there: the log level decides whether it writes.
type chain struct {
	log     querylog.QueryLog
	reg     prometheus.Registerer
	metrics bool
	cache   bool
}

func newChain(cfg config.Config, reg prometheus.Registerer) chain {
	return chain{
		log:     querylog.NewQueryLog(cfg.Database.SlowQueryThreshold),
		reg:     reg,
		metrics: cfg.Repository.Metrics.Enabled,
		cache:   cfg.Repository.Cache.Enabled,
	}
}

// layers names the layers of the chain, storage first.
func (c chain) layers() []string {
	layers := []string{layerStorage, layerQueryLog}
	if c.metrics {
		layers = append(layers, layerQueryMetrics)
	}
	if c.cache {
		layers = append(layers, layerCache)
	}
	return layers
}

// wire wraps a storage repository in the chain's layers.
func wire[R any](c chain, storage R, logged func(R, querylog.QueryLog) R, measured func(R, prometheus.Registerer) R, cached func(R) R) R {
	repo := logged(storage, c.log)
	if c.metrics {
		repo = measured(repo, c.reg)
	}
	if c.cache {
		repo = cached(repo)
	}
	return repo
}

// waitForRollForward waits until the roll-forward job has stopped (done is
// closed), at most bound. Past it, it logs at Error and returns: shutdown
// goes on without the job.
func waitForRollForward(ctx context.Context, log *slog.Logger, done <-chan struct{}, bound time.Duration) {
	timer := time.NewTimer(bound)
	defer timer.Stop()
	select {
	case <-done:
	case <-timer.C:
		log.LogAttrs(ctx, slog.LevelError, "the roll-forward job did not stop in time: shutting down without it",
			observability.Millis(observability.KeyTimeoutMS, bound))
	}
}
