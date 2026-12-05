package main

import (
	"context"
	"errors"
	"log/slog"
	"net"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"golang.org/x/sync/errgroup"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/mcp"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// newPublicHandler builds the public router: the API pipeline, and the MCP
// endpoint. /metrics is deliberately not here; see newMetricsServer.
//
// Every request gets, in this order: a server-generated request id; request
// logging and metrics; a panic recoverer (inside the metrics so that a panic
// is still logged and counted as a 500); and the per-request deadline. These
// are the transport's concerns, done once per request; authentication and
// household resolution will join them and put their result in the context.
//
// After routing, API requests go through the pipeline (body limit, contract
// validation, exact property names, binding, strict middlewares, handler).
// MCP tool calls go through that same pipeline handler, apiHandler, as
// requests of their own (see mcp.Tool), so the two cannot drift apart.
//
// The MCP endpoint is not exempt from the body limit and the deadline: it runs
// stateless with plain JSON responses and refuses JSON-RPC batches (see
// mcp.Server.Handler), so each request carries one message, answered in the
// same response, and there is no long-lived stream to protect.
// If a tool ever needs more time, raise http.request-timeout for everything
// rather than exempting the endpoint silently.
func newPublicHandler(apiHandler http.Handler, mcpServer *mcp.Server, metrics *observability.Metrics, cfg config.HTTPConfig, logger *slog.Logger) http.Handler {
	r := chi.NewRouter()
	r.NotFound(api.NotFound)
	r.MethodNotAllowed(api.MethodNotAllowed)
	r.Use(
		observability.RequestID,
		metrics.Middleware(logger),
		metrics.Recoverer(),
		middleware.Timeout(cfg.RequestTimeout),
	)
	// Inline middleware runs after routing, so a refused body is still
	// recorded under the route.
	r.With(api.MaxBody(cfg.MaxBodyBytes)).Handle("/mcp", mcpServer.Handler())
	r.Mount("/", apiHandler)
	return r
}

// newAPI builds the API pipeline and the MCP server that sends its tool calls
// through it.
func newAPI(h gen.StrictServerInterface, metrics *observability.Metrics, cfg config.HTTPConfig, logger *slog.Logger, version string) (http.Handler, *mcp.Server, error) {
	apiHandler, err := api.NewHandler(h, api.PipelineConfig{MaxBodyBytes: cfg.MaxBodyBytes})
	if err != nil {
		return nil, nil, err
	}
	mcpServer, err := mcp.New(mcp.Config{
		API:         apiHandler,
		Logger:      logger,
		Registerer:  metrics.Registerer(),
		RecordPanic: metrics.RecordPanic,
		Version:     version,
	})
	if err != nil {
		return nil, nil, err
	}
	return apiHandler, mcpServer, nil
}

// newMetricsServer serves /metrics and nothing else. It listens on its own
// address, for the operator and Prometheus only.
func newMetricsServer(ctx context.Context, metrics *observability.Metrics, cfg config.HTTPConfig) *http.Server {
	mux := http.NewServeMux()
	mux.Handle("GET /metrics", metrics.Handler())
	return newServer(ctx, mux, cfg)
}

// newServer applies the connection limits shared by both listeners.
func newServer(ctx context.Context, h http.Handler, cfg config.HTTPConfig) *http.Server {
	return &http.Server{
		Handler:           h,
		ReadHeaderTimeout: cfg.ReadHeaderTimeout,
		ReadTimeout:       cfg.ReadTimeout,
		WriteTimeout:      cfg.WriteTimeout,
		IdleTimeout:       cfg.IdleTimeout,
		MaxHeaderBytes:    cfg.MaxHeaderBytes,
		// Requests must outlive the root context's cancellation, or every
		// in-flight request would be cancelled the moment a signal arrives and
		// nothing could drain. Their lifetime is bounded by the request timeout
		// and, on shutdown, by the shutdown timeout. Values still flow through.
		BaseContext: func(net.Listener) context.Context { return context.WithoutCancel(ctx) },
	}
}

// boundServer is a server with the listener it will serve on.
type boundServer struct {
	name string
	srv  *http.Server
	ln   net.Listener
}

// runServers serves every server until ctx is cancelled or one fails, then
// drains in-flight requests for at most shutdownTimeout and force-closes
// whatever is left.
func runServers(ctx context.Context, logger *slog.Logger, shutdownTimeout time.Duration, servers ...boundServer) error {
	g, gctx := errgroup.WithContext(ctx)
	for _, s := range servers {
		g.Go(func() error {
			logger.InfoContext(gctx, "listening", "server", s.name, "addr", s.ln.Addr().String())
			if err := s.srv.Serve(s.ln); !errors.Is(err, http.ErrServerClosed) {
				return err
			}
			return nil
		})
	}
	g.Go(func() error {
		<-gctx.Done()
		logger.InfoContext(ctx, "shutting down")
		// Detach from cancellation: the drain must outlive the signal.
		shutdownCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), shutdownTimeout)
		defer cancel()
		var errs []error
		for _, s := range servers {
			if err := s.srv.Shutdown(shutdownCtx); err != nil {
				errs = append(errs, err)
				_ = s.srv.Close() // the drain ran out of time: cut what is left
			}
		}
		return errors.Join(errs...)
	})
	return g.Wait()
}
