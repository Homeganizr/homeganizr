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

	"github.com/homeganizr/homeganizr/backend/internal/cache"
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

	metrics := observability.NewMetrics()
	repo, layers := healthRepository(pool, cfg, metrics.Registerer())
	log.LogAttrs(ctx, slog.LevelInfo, "repository chain wired", slog.Any(keyLayers, layers))

	h := handler.New(service.NewHealthService(repo, version), service.NewScheduleService(time.Now))
	apiHandler, mcpServer, err := newAPI(h, metrics, cfg.HTTP, log, version)
	if err != nil {
		return err
	}
	public := newPublicHandler(apiHandler, mcpServer, metrics, cfg.HTTP, log)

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

	err = runServers(ctx, cfg.HTTP.ShutdownTimeout,
		boundServer{name: serverAPI, srv: newServer(ctx, public, cfg.HTTP), ln: publicLn},
		boundServer{name: serverMetrics, srv: newMetricsServer(ctx, metrics, cfg.HTTP), ln: metricsLn},
	)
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

// healthRepository wires the layer chain, from storage up: postgres, query
// log, then query metrics and cache when enabled, then the services. A
// disabled layer is simply absent. The query log is always there: the log
// level decides whether it writes. It returns the layers, storage first.
func healthRepository(pool *pgxpool.Pool, cfg config.Config, reg prometheus.Registerer) (repository.HealthRepository, []string) {
	layers := []string{layerStorage, layerQueryLog}
	var repo repository.HealthRepository = postgres.NewHealthRepository(pool)
	repo = repolog.NewHealthRepository(repo, repolog.NewQueryLog(cfg.Database.SlowQueryThreshold))
	if cfg.Repository.Metrics.Enabled {
		repo = repometrics.NewHealthRepository(repo, reg)
		layers = append(layers, layerQueryMetrics)
	}
	if cfg.Repository.Cache.Enabled {
		repo = cache.NewHealthRepository(repo)
		layers = append(layers, layerCache)
	}
	return repo, layers
}
