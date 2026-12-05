package main

import (
	"context"
	"log/slog"
	"net"

	"github.com/spf13/cobra"

	"github.com/homeganizr/homeganizr/backend/internal/cache"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/mcp"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/repometrics"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

func newServeCmd(version string, logger *slog.Logger) *cobra.Command {
	return &cobra.Command{
		Use:   "serve",
		Short: "Run the HTTP server",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			cfg, err := config.Load(cmd.Flags())
			if err != nil {
				return err
			}
			return serve(cmd.Context(), cfg, version, logger)
		},
	}
}

func serve(ctx context.Context, cfg config.Config, version string, logger *slog.Logger) error {
	pool, err := postgres.NewPool(ctx, cfg.DatabaseURL, postgres.PoolConfig{
		MaxConns:                 int32(cfg.Database.MaxConns), //nolint:gosec // validated positive, set by the operator
		MaxConnLifetime:          cfg.Database.MaxConnLifetime,
		StatementTimeout:         cfg.Database.StatementTimeout,
		IdleInTransactionTimeout: cfg.Database.IdleInTransactionTimeout,
	})
	if err != nil {
		return err
	}
	defer pool.Close()

	metrics := observability.NewMetrics()

	// Layer chain: handler -> service -> (cache) -> (metrics) -> postgres.
	// A disabled layer is simply absent.
	var repo repository.HealthRepository = postgres.NewHealthRepository(pool)
	if cfg.Repository.Metrics.Enabled {
		repo = repometrics.NewHealthRepository(repo, metrics.Registerer())
	}
	if cfg.Repository.Cache.Enabled {
		repo = cache.NewHealthRepository(repo)
	}
	h := handler.New(service.NewHealthService(repo, version))
	mcpServer, err := mcp.New(mcp.Config{
		API:        h,
		Logger:     logger,
		Registerer: metrics.Registerer(),
		Version:    version,
	})
	if err != nil {
		return err
	}
	public, err := newPublicHandler(h, mcpServer, metrics, cfg.HTTP, logger)
	if err != nil {
		return err
	}

	var lc net.ListenConfig
	publicLn, err := lc.Listen(ctx, "tcp", cfg.Addr)
	if err != nil {
		return err
	}
	metricsLn, err := lc.Listen(ctx, "tcp", cfg.Metrics.Addr)
	if err != nil {
		_ = publicLn.Close()
		return err
	}
	logger.InfoContext(ctx, "starting", "version", version,
		"cache", cfg.Repository.Cache.Enabled, "metrics", cfg.Repository.Metrics.Enabled)

	if err := runServers(ctx, logger, cfg.HTTP.ShutdownTimeout,
		boundServer{name: "api", srv: newServer(ctx, public, cfg.HTTP), ln: publicLn},
		boundServer{name: "metrics", srv: newMetricsServer(ctx, metrics, cfg.HTTP), ln: metricsLn},
	); err != nil {
		return err
	}
	logger.InfoContext(ctx, "stopped")
	return nil
}
