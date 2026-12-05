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
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/mcp"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// newPublicHandler builds the public router: the API, and the MCP endpoint.
// /metrics is deliberately not here; see newMetricsServer.
//
// Every request gets, in this order: a server-generated request id; request
// logging and metrics; a panic recoverer (inside the metrics so that a panic
// is still logged and counted as a 500); the body-size limit; the per-request
// deadline; and validation against the API contract.
//
// The MCP endpoint is not exempt from the body limit and the deadline: it runs
// stateless with plain JSON responses (see mcp.Server.Handler), so each call is
// an ordinary request/response and there is no long-lived stream to protect.
// If a tool ever needs more time, raise http.request-timeout for everything
// rather than exempting the endpoint silently.
func newPublicHandler(h *handler.Handler, mcpServer *mcp.Server, metrics *observability.Metrics, cfg config.HTTPConfig, logger *slog.Logger) (http.Handler, error) {
	validate, err := api.Validator("/mcp") // /mcp is not part of the contract
	if err != nil {
		return nil, err
	}
	r := chi.NewRouter()
	r.Use(
		observability.RequestID,
		metrics.Middleware(logger),
		metrics.Recoverer(),
		api.MaxBody(cfg.MaxBodyBytes),
		middleware.Timeout(cfg.RequestTimeout),
		validate,
	)
	r.Handle("/mcp", mcpServer.Handler())
	gen.HandlerFromMux(gen.NewStrictHandlerWithOptions(h, nil, api.StrictOptions()), r)
	return r, nil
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
