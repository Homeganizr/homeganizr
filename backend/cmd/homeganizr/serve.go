package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/spf13/cobra"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/cache"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/repolog"
	"github.com/homeganizr/homeganizr/backend/internal/repometrics"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

const keyLayers = "layers"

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

	pool, err := postgres.NewPool(ctx, string(cfg.DatabaseURL), postgres.PoolConfig{
		MaxConns:                 int32(cfg.Database.MaxConns), //nolint:gosec // validated positive, set by the operator
		MaxConnLifetime:          cfg.Database.MaxConnLifetime,
		StatementTimeout:         cfg.Database.StatementTimeout,
		IdleInTransactionTimeout: cfg.Database.IdleInTransactionTimeout,
	})
	if err != nil {
		return fmt.Errorf("database: %w", err)
	}
	// Closed after the servers have drained (below), or here on a failed start.
	poolOpen := true
	defer func() {
		if poolOpen {
			postgres.ClosePool(ctx, pool)
		}
	}()
	if err := postgres.CheckServerVersion(ctx, pool); err != nil {
		return err
	}
	// Row-level security is what keeps households apart in the database: it
	// does nothing for a superuser or a role that bypasses it, and a role
	// that owns or can create objects can take it apart. serve refuses to run
	// as any of them.
	if err := postgres.CheckApplicationRole(ctx, pool); err != nil {
		return err
	}

	if !cfg.Session.CookieSecure {
		// For plain-HTTP development only: the cookie then travels over
		// HTTP, without the __Host- prefix that stops a sibling site from
		// setting it.
		log.LogAttrs(ctx, slog.LevelWarn, "session cookie is not secure: serve the app over HTTPS and keep session.cookie-secure on outside development")
	}

	metrics := observability.NewMetrics()
	app, err := wireApp(ctx, wiring{
		pool: pool, health: postgres.NewHealthRepository(pool), cfg: cfg,
		reg: metrics.Registerer(), version: version, now: time.Now,
		hashing: service.DefaultPasswordConfig,
	})
	if err != nil {
		return err
	}
	apiHandler, mcpServer, err := newAPI(app.handler, metrics, cfg.HTTP, log, version, app.auth)
	if err != nil {
		return err
	}
	public := newPublicHandler(apiHandler, mcpServer, metrics, cfg.HTTP, log, app.clients)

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

	// The sweep of expired sessions and stale counters runs beside the
	// servers, from now until they have stopped.
	sweepCtx, stopSweep := context.WithCancel(ctx)
	swept := make(chan struct{})
	go func() {
		defer close(swept)
		app.sweeper.Run(sweepCtx)
	}()
	err = runServers(ctx, cfg.HTTP.ShutdownTimeout,
		boundServer{name: serverAPI, srv: newServer(ctx, public, cfg.HTTP), ln: publicLn},
		boundServer{name: serverMetrics, srv: newMetricsServer(ctx, metrics, cfg.HTTP), ln: metricsLn},
	)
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
	clients *clientaddr.Resolver
	sweeper service.Sweeper
	// passwords is the hasher and its queue.
	passwords *service.Passwords
}

// wiring is what wireApp builds from.
type wiring struct {
	pool    *pgxpool.Pool
	health  repository.HealthRepository // the health check's storage
	cfg     config.Config
	reg     prometheus.Registerer
	version string
	now     func() time.Time
	// hashing is how passwords are hashed, given the queue's bounds:
	// service.DefaultPasswordConfig in serve, a cheaper one in most tests.
	hashing func(maxConcurrent, maxWaiting, maxPerClient int) service.PasswordConfig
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
		func(r repository.HealthRepository, l repolog.QueryLog) repository.HealthRepository {
			return repolog.NewHealthRepository(r, l)
		},
		func(r repository.HealthRepository, g prometheus.Registerer) repository.HealthRepository {
			return repometrics.NewHealthRepository(r, g)
		},
		func(r repository.HealthRepository) repository.HealthRepository { return cache.NewHealthRepository(r) })
	households := wire(c, repository.HouseholdRepository(postgres.NewHouseholdRepository()),
		func(r repository.HouseholdRepository, l repolog.QueryLog) repository.HouseholdRepository {
			return repolog.NewHouseholdRepository(r, l)
		},
		func(r repository.HouseholdRepository, g prometheus.Registerer) repository.HouseholdRepository {
			return repometrics.NewHouseholdRepository(r, g)
		},
		func(r repository.HouseholdRepository) repository.HouseholdRepository {
			return cache.NewHouseholdRepository(r)
		})
	members := wire(c, repository.MemberRepository(postgres.NewMemberRepository()),
		func(r repository.MemberRepository, l repolog.QueryLog) repository.MemberRepository {
			return repolog.NewMemberRepository(r, l)
		},
		func(r repository.MemberRepository, g prometheus.Registerer) repository.MemberRepository {
			return repometrics.NewMemberRepository(r, g)
		},
		func(r repository.MemberRepository) repository.MemberRepository { return cache.NewMemberRepository(r) })
	credentials := wire(c, repository.CredentialRepository(postgres.NewCredentialRepository()),
		func(r repository.CredentialRepository, l repolog.QueryLog) repository.CredentialRepository {
			return repolog.NewCredentialRepository(r, l)
		},
		func(r repository.CredentialRepository, g prometheus.Registerer) repository.CredentialRepository {
			return repometrics.NewCredentialRepository(r, g)
		},
		func(r repository.CredentialRepository) repository.CredentialRepository {
			return cache.NewCredentialRepository(r)
		})
	sessions := wire(c, repository.SessionRepository(postgres.NewSessionRepository()),
		func(r repository.SessionRepository, l repolog.QueryLog) repository.SessionRepository {
			return repolog.NewSessionRepository(r, l)
		},
		func(r repository.SessionRepository, g prometheus.Registerer) repository.SessionRepository {
			return repometrics.NewSessionRepository(r, g)
		},
		func(r repository.SessionRepository) repository.SessionRepository {
			return cache.NewSessionRepository(r)
		})
	throttles := wire(c, repository.ThrottleRepository(postgres.NewThrottleRepository()),
		func(r repository.ThrottleRepository, l repolog.QueryLog) repository.ThrottleRepository {
			return repolog.NewThrottleRepository(r, l)
		},
		func(r repository.ThrottleRepository, g prometheus.Registerer) repository.ThrottleRepository {
			return repometrics.NewThrottleRepository(r, g)
		},
		func(r repository.ThrottleRepository) repository.ThrottleRepository {
			return cache.NewThrottleRepository(r)
		})
	rateLimits := wire(c, repository.RateLimitRepository(postgres.NewRateLimitRepository()),
		func(r repository.RateLimitRepository, l repolog.QueryLog) repository.RateLimitRepository {
			return repolog.NewRateLimitRepository(r, l)
		},
		func(r repository.RateLimitRepository, g prometheus.Registerer) repository.RateLimitRepository {
			return repometrics.NewRateLimitRepository(r, g)
		},
		func(r repository.RateLimitRepository) repository.RateLimitRepository {
			return cache.NewRateLimitRepository(r)
		})
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "repository chain wired", slog.Any(keyLayers, c.layers()))

	householdTx := postgres.NewTransactor(pool)
	accounts := service.NewAccountService(service.AccountDeps{
		Households: households, Members: members, Credentials: credentials,
		Sessions: sessions, Throttles: throttles, RateLimits: rateLimits,
		HouseholdTx: householdTx, IdentityTx: postgres.NewIdentityTransactor(pool),
		Passwords: passwords, Now: now,
	}, service.AccountConfig{
		CreationOpen:         cfg.Households.CreationOpen,
		CreationLimit:        cfg.Households.CreationLimit,
		CreationNetworkLimit: cfg.Households.CreationNetworkLimit,
		CreationWindow:       cfg.Households.CreationWindow,
		EmailLimit:           cfg.SignIn.EmailLimit,
		EmailWindow:          cfg.SignIn.EmailWindow,
		NetworkLimit:         cfg.SignIn.NetworkLimit,
		MaxCounterRows:       int64(cfg.Counters.MaxRows),
		SweepInterval:        cfg.Sweep.Interval,
	})
	schedules := service.NewScheduleService(now, households, householdTx,
		service.NewMemberLimiter(cfg.Preview.RatePerMinute, cfg.Preview.Burst, now))
	cookie := api.NewSessionCookie(cfg.Session.CookieSecure, service.SessionLifetime)
	return app{
		handler:   handler.New(service.NewHealthService(health, w.version), schedules, accounts, cookie),
		auth:      apiAuth{authenticator: accounts, carriers: []api.Carrier{cookie}},
		clients:   clientaddr.New(trusted),
		sweeper:   service.Sweeper{Accounts: accounts, Interval: cfg.Sweep.Interval},
		passwords: passwords,
	}, nil
}

// apiAuth is how the pipeline identifies requests: the authenticator, and
// the carriers a proof can arrive in, in the order they are read.
type apiAuth struct {
	authenticator api.Authenticator
	carriers      []api.Carrier
}

// chain is the repository layer configuration every repository is wired
// with, from storage up: postgres, query log, then query metrics and cache
// when enabled, then the services. A disabled layer is simply absent. The
// query log is always there: the log level decides whether it writes.
type chain struct {
	log     repolog.QueryLog
	reg     prometheus.Registerer
	metrics bool
	cache   bool
}

func newChain(cfg config.Config, reg prometheus.Registerer) chain {
	return chain{
		log:     repolog.NewQueryLog(cfg.Database.SlowQueryThreshold),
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
func wire[R any](c chain, storage R, logged func(R, repolog.QueryLog) R, measured func(R, prometheus.Registerer) R, cached func(R) R) R {
	repo := logged(storage, c.log)
	if c.metrics {
		repo = measured(repo, c.reg)
	}
	if c.cache {
		repo = cached(repo)
	}
	return repo
}
