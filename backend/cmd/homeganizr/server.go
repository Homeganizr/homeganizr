package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"golang.org/x/sync/errgroup"

	"github.com/homeganizr/homeganizr/backend/internal/agentsetup"
	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/mcp"
	"github.com/homeganizr/homeganizr/backend/internal/oauthweb"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// newPublicHandler builds the public router: the API pipeline, and the MCP
// endpoint. /metrics is deliberately not here; see newMetricsServer.
// API requests get Cache-Control before any middleware can answer them.
//
// Every request gets, in this order: a server-generated request id; request
// logging and metrics (one line per request, at Debug for the health check so
// that probes do not flood the log); a panic recoverer (inside the metrics so
// that a panic is still logged and counted as a 500); and the per-request
// deadline; then the client's network address (clientaddr), for the limits
// kept per address. These are the transport's concerns, done once per
// request. Who the request comes from is decided later, per operation, in
// the pipeline (api.Authenticator), so that MCP tool calls go through it too.
// The language (i18n.Middleware) is chosen here too, so MCP tool calls, which
// carry the context and no headers into the pipeline, answer in it as well.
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
//
// The operations that take a file are the one exception, over HTTP: their
// limit is the contract's and their time is http.upload-timeout (see
// internal/api/upload.go).
//
// oauth connects assistants: what they need to find their way (/.well-known),
// and the page on which a member approves (/oauth). It is not part of the
// contract either, and has limits of its own. nil serves none.
//
// agentSetup serves the public page that tells an agent how to connect
// (agentsetup.Path). Like /mcp it is not part of the HTTP API's contract. It
// needs no sign-in and reads nothing of the request. nil serves none.
//
// web serves the built web app from the same origin; nil serves the API
// alone. A GET or HEAD outside /api and /mcp goes to it: a path under /api or
// /mcp that matches no route, and every other method, stay with the API's own
// answers (see withWeb).
func newPublicHandler(apiHandler http.Handler, mcpServer *mcp.Server, metrics *observability.Metrics, cfg config.HTTPConfig, logger *slog.Logger, clients *clientaddr.Resolver, oauth *oauthweb.Server, agentSetup, web http.Handler) http.Handler {
	r := chi.NewRouter()
	r.NotFound(api.NotFound)
	r.MethodNotAllowed(api.MethodNotAllowed)
	r.Use(
		api.NoStore,
		observability.RequestID,
		i18n.Middleware,
		metrics.Middleware(logger, healthRoute, observability.RouteWeb),
		metrics.Recoverer(),
		observability.TimeoutBy(api.UploadTimeout(cfg.RequestTimeout, cfg.UploadTimeout)),
		clients.Middleware,
	)
	// Inline middleware runs after routing, so a refused body is still
	// recorded under the route.
	r.With(api.MaxBody(cfg.MaxBodyBytes)).Handle("/mcp", mcpServer.Handler())
	if oauth != nil {
		oauth.Routes(r)
	}
	if agentSetup != nil {
		r.Method(http.MethodGet, agentsetup.Path, agentSetup)
		r.Method(http.MethodHead, agentsetup.Path, agentSetup)
	}
	r.Mount("/", withWeb(apiHandler, web))
	return r
}

// withWeb sends the reads of the web app's pages and files to web, and
// everything else to the API pipeline: the API answers its own unknown paths
// and refuses what it does not serve, with its JSON errors, never with the
// page. A nil web changes nothing.
func withWeb(apiHandler, web http.Handler) http.Handler {
	if web == nil {
		return apiHandler
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if (r.Method == http.MethodGet || r.Method == http.MethodHead) && !isAPIPath(r.URL.Path) {
			// Its own label in the metrics and the request line (logged at
			// Debug below 400, like the health check): a page load is many
			// requests, and none of them is an unmatched path.
			observability.SetRoute(r.Context(), observability.RouteWeb)
			web.ServeHTTP(w, r)
			return
		}
		apiHandler.ServeHTTP(w, r)
	})
}

// isAPIPath reports whether p is the HTTP API's or the MCP endpoint's: the
// two namespaces the web app never answers in.
func isAPIPath(p string) bool {
	return p == "/api" || strings.HasPrefix(p, "/api/") || p == "/mcp" || strings.HasPrefix(p, "/mcp/")
}

// healthRoute is the health check's route pattern (operation getHealth),
// polled by probes: its request line is logged at Debug.
const healthRoute = "/api/v1/health"

// Listener names, in the server attribute of their log lines.
const (
	serverAPI     = "api"
	serverMetrics = "metrics"
)

// newAPI builds the API pipeline and the MCP server that sends its tool calls
// through it.
func newAPI(h gen.StrictServerInterface, metrics *observability.Metrics, cfg config.HTTPConfig, logger *slog.Logger, version string, a apiAuth) (http.Handler, *mcp.Server, error) {
	apiHandler, err := api.NewHandler(h, api.PipelineConfig{
		MaxBodyBytes:  cfg.MaxBodyBytes,
		Authenticator: a.authenticator,
		Carriers:      a.carriers,
		Devices:       a.devices,
		PublicDemo:    a.publicDemo,
	})
	if err != nil {
		return nil, nil, err
	}
	mcpServer, err := mcp.New(mcp.Config{
		API:         apiHandler,
		Logger:      logger,
		Registerer:  metrics.Registerer(),
		RecordPanic: metrics.RecordPanic,
		Version:     version,
		Policy:      a.policy,
		Gate:        a.gate,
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

// newServer applies the connection limits shared by both listeners. What
// net/http itself reports (a failed TLS handshake, a broken connection) is
// logged at Warn through the context's logger instead of the standard log.
// A panic that reaches net/http, because it was raised ahead of the recoverer,
// is logged without its value (observability.NewServerErrorHandler).
func newServer(ctx context.Context, h http.Handler, cfg config.HTTPConfig) *http.Server {
	return &http.Server{
		// The one bridge to the standard log package: net/http only takes a
		// *log.Logger. It writes through the context logger's handler.
		ErrorLog:          slog.NewLogLogger(observability.NewServerErrorHandler(observability.FromContext(ctx).Handler()), slog.LevelWarn), //nolint:forbidigo // net/http's ErrorLog bridge, the single exception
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
// drains in-flight requests for at most shutdownTimeout. A server still busy
// when the time is up is closed, cutting its requests off, with a Warn: the
// shutdown is then complete, not failed.
func runServers(ctx context.Context, shutdownTimeout time.Duration, servers ...boundServer) error {
	log := observability.FromContext(ctx)
	g, gctx := errgroup.WithContext(ctx)
	for _, s := range servers {
		server := slog.String(observability.KeyServer, s.name)
		g.Go(func() error {
			log.LogAttrs(gctx, slog.LevelDebug, "server goroutine started", server)
			defer log.LogAttrs(gctx, slog.LevelDebug, "server goroutine stopped", server)
			if err := s.srv.Serve(s.ln); !errors.Is(err, http.ErrServerClosed) {
				// Returned, and logged once by the command.
				return fmt.Errorf("%s server: %w", s.name, err)
			}
			return nil
		})
	}
	g.Go(func() error {
		log.LogAttrs(gctx, slog.LevelDebug, "shutdown goroutine started")
		defer log.LogAttrs(ctx, slog.LevelDebug, "shutdown goroutine stopped")
		<-gctx.Done()
		log.LogAttrs(ctx, slog.LevelInfo, "shutdown started: draining in-flight requests", observability.Millis(observability.KeyTimeoutMS, shutdownTimeout))
		// Detach from cancellation: the drain must outlive the signal.
		shutdownCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), shutdownTimeout)
		defer cancel()
		var errs []error
		for _, s := range servers {
			server := slog.String(observability.KeyServer, s.name)
			err := s.srv.Shutdown(shutdownCtx)
			if err == nil {
				log.LogAttrs(ctx, slog.LevelInfo, "server stopped", server)
				continue
			}
			if errors.Is(err, context.DeadlineExceeded) {
				log.LogAttrs(ctx, slog.LevelWarn, "shutdown timeout reached: closing the requests still running", server,
					observability.Millis(observability.KeyTimeoutMS, shutdownTimeout))
			} else {
				errs = append(errs, fmt.Errorf("%s server shutdown: %w", s.name, err))
			}
			if err := s.srv.Close(); err != nil {
				errs = append(errs, fmt.Errorf("%s server close: %w", s.name, err))
				continue
			}
			log.LogAttrs(ctx, slog.LevelInfo, "server stopped", server)
		}
		return errors.Join(errs...)
	})
	return g.Wait()
}
