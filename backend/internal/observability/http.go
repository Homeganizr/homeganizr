// Package observability provides request logging and Prometheus metrics.
// It never records request bodies or any user content.
package observability

import (
	"context"
	"log/slog"
	"net/http"
	"runtime/debug"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

// Metrics records request count and duration.
type Metrics struct {
	registry *prometheus.Registry
	requests *prometheus.CounterVec
	duration *prometheus.HistogramVec
	panics   prometheus.Counter
}

func NewMetrics() *Metrics {
	m := &Metrics{
		registry: prometheus.NewRegistry(),
		requests: prometheus.NewCounterVec(prometheus.CounterOpts{
			Name: "homeganizr_http_requests_total",
			Help: "HTTP requests by method, route pattern and status.",
		}, []string{"method", "route", "status"}),
		duration: prometheus.NewHistogramVec(prometheus.HistogramOpts{
			Name:    "homeganizr_http_request_duration_seconds",
			Help:    "HTTP request duration by method, route pattern and status.",
			Buckets: prometheus.DefBuckets,
		}, []string{"method", "route", "status"}),
	}
	m.panics = prometheus.NewCounter(prometheus.CounterOpts{
		Name: "homeganizr_http_panics_total",
		Help: "Panics recovered and answered with an internal error, in HTTP handlers and MCP tool calls.",
	})
	m.registry.MustRegister(m.requests, m.duration, m.panics)
	return m
}

// Registerer lets other components register their collectors on /metrics.
func (m *Metrics) Registerer() prometheus.Registerer { return m.registry }

// Handler serves /metrics.
func (m *Metrics) Handler() http.Handler {
	return promhttp.HandlerFor(m.registry, promhttp.HandlerOpts{})
}

// MethodLabel maps an HTTP method to a bounded label value. Go accepts any
// method token, so the raw value must never become a metric label or an
// unbounded log field: anything outside the standard set is OTHER.
func MethodLabel(method string) string {
	switch method {
	case http.MethodGet, http.MethodHead, http.MethodPost, http.MethodPut, http.MethodPatch,
		http.MethodDelete, http.MethodOptions, http.MethodConnect, http.MethodTrace:
		return method
	}
	return "OTHER"
}

// routePattern returns the matched chi route pattern, or "unmatched". A
// request that reached a mounted router without matching a route there has
// only the mount's catch-all pattern ("/*"), which is not a route either.
func routePattern(r *http.Request) string {
	if rc := chi.RouteContext(r.Context()); rc != nil {
		if p := rc.RoutePattern(); p != "" && p != "/*" {
			return p
		}
	}
	return "unmatched"
}

// Middleware records metrics and writes one structured log line per request.
func (m *Metrics) Middleware(logger *slog.Logger) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			start := time.Now()
			logger := logger.With(slog.String("request_id", RequestIDFrom(r.Context())))
			ctx := WithLogger(r.Context(), logger)
			r = r.WithContext(ctx)
			ww := middleware.NewWrapResponseWriter(w, r.ProtoMajor)
			next.ServeHTTP(ww, r)

			status := ww.Status()
			if status == 0 {
				status = http.StatusOK
			}
			route := routePattern(r)
			elapsed := time.Since(start)
			method := MethodLabel(r.Method)
			labels := []string{method, route, strconv.Itoa(status)}
			m.requests.WithLabelValues(labels...).Inc()
			m.duration.WithLabelValues(labels...).Observe(elapsed.Seconds())

			logger.LogAttrs(ctx, slog.LevelInfo, "request",
				slog.String("method", method),
				slog.String("route", route),
				slog.Int("status", status),
				slog.Float64("duration_ms", float64(elapsed.Microseconds())/1000),
				slog.String("household_id", ""), // filled in once tenancy exists
			)
		})
	}
}

// RecordPanic counts a recovered panic and logs it at Error with the stack.
// Call it from the deferred function that recovered, so that the stack still
// shows where the panic happened. HTTP handlers and MCP tool calls share it.
func (m *Metrics) RecordPanic(ctx context.Context, recovered any) {
	m.panics.Inc()
	Logger(ctx).ErrorContext(ctx, "panic in handler",
		slog.Any("panic", recovered), slog.String("stack", string(debug.Stack())))
}

// Recoverer turns a handler panic into a logged, counted 500 in the standard
// Error shape. Place it inside Middleware, so the request is still logged and
// recorded with status 500.
func (m *Metrics) Recoverer() func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			ctx := r.Context()
			defer func() {
				rec := recover()
				if rec == nil {
					return
				}
				if rec == http.ErrAbortHandler { //nolint:errorlint // sentinel panic value, not an error chain
					panic(rec)
				}
				m.RecordPanic(ctx, rec)
				w.Header().Set("Content-Type", "application/json")
				w.WriteHeader(http.StatusInternalServerError)
				_, _ = w.Write([]byte(`{"code":"internal","message":"internal error"}` + "\n"))
			}()
			next.ServeHTTP(w, r)
		})
	}
}
