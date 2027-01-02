package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/agentsetup"
	"github.com/homeganizr/homeganizr/backend/internal/appversion"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/querylog"
)

type pinger struct {
	mu       sync.Mutex
	deadline time.Time
	hasDL    bool
	pings    int
	err      error
}

func (p *pinger) calls() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.pings
}

func (p *pinger) Ping(ctx context.Context) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.pings++
	p.deadline, p.hasDL = ctx.Deadline()
	return p.err
}

func testHTTPConfig() config.HTTPConfig {
	return config.HTTPConfig{
		ReadHeaderTimeout: time.Second, ReadTimeout: 5 * time.Second, WriteTimeout: 5 * time.Second,
		IdleTimeout: time.Minute, RequestTimeout: 2 * time.Second, ShutdownTimeout: 5 * time.Second,
		MaxHeaderBytes: 64 << 10, MaxBodyBytes: 1024, UploadTimeout: 20 * time.Second,
	}
}

type stack struct {
	public  http.Handler
	metrics *observability.Metrics
	pinger  *pinger
	logs    *logtest.Recorder
}

func newStack(t *testing.T, cfg config.HTTPConfig) stack {
	return newStackWith(t, cfg, &pinger{})
}

// newStackWith is the real public handler over the health check's real
// chain: handler, service, query log, and p as storage. It has no database
// and nobody can sign in to it: every secured operation answers
// not_signed_in. newAppStack is the whole app, over a database.
func newStackWith(t *testing.T, cfg config.HTTPConfig, p *pinger) stack {
	t.Helper()
	return newStackWithWeb(t, cfg, p, nil)
}

// newStackWithWeb is newStackWith with web as the web app the server serves.
func newStackWithWeb(t *testing.T, cfg config.HTTPConfig, p *pinger, web http.Handler) stack {
	t.Helper()
	logger, rec := logtest.New(t)
	m := observability.NewMetrics()
	repo := querylog.NewHealthRepository(p, querylog.NewQueryLog(time.Hour))
	h := handler.New(service.NewHealthService(repo, "t"), nil, nil, nil)
	apiHandler, srv, err := newAPI(h, m, cfg, logger, "t", apiAuth{})
	require.NoError(t, err)
	return stack{public: newPublicHandler(apiHandler, srv, m, cfg, logger, clientaddr.New(nil), nil, agentsetup.New("https://web.example.test", "t", agentsetup.Normal), web), metrics: m, pinger: p, logs: rec}
}

func (s stack) do(t *testing.T, method, target, body string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequestWithContext(t.Context(), method, target, strings.NewReader(body))
	rec := httptest.NewRecorder()
	s.public.ServeHTTP(rec, req)
	return rec
}

func (s stack) scrape(t *testing.T) string {
	t.Helper()
	rec := httptest.NewRecorder()
	newMetricsServer(t.Context(), s.metrics, testHTTPConfig()).Handler.
		ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/metrics", nil))
	require.Equal(t, http.StatusOK, rec.Code)
	return rec.Body.String()
}

func TestPublicAPICacheControl(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	for _, tt := range []struct {
		name, method, path, body string
		status                   int
		cacheControl             string
	}{
		{name: "success", method: http.MethodGet, path: healthRoute, status: http.StatusOK, cacheControl: "no-store"},
		{name: "unauthorized", method: http.MethodGet, path: "/api/v1/me", status: http.StatusUnauthorized, cacheControl: "no-store"},
		{name: "body limit", method: http.MethodPost, path: "/api/v1/session", body: strings.Repeat("x", 2048), status: http.StatusRequestEntityTooLarge, cacheControl: "no-store"},
		{name: "unknown API route", method: http.MethodGet, path: "/api/v1/missing", status: http.StatusNotFound, cacheControl: "no-store"},
		{name: "wrong method", method: http.MethodPost, path: healthRoute, status: http.StatusMethodNotAllowed, cacheControl: "no-store"},
		{name: "namespace root", method: http.MethodGet, path: "/api", status: http.StatusNotFound, cacheControl: "no-store"},
		{name: "MCP body limit", method: http.MethodPost, path: "/mcp", body: strings.Repeat("x", 2048), status: http.StatusRequestEntityTooLarge},
		{name: "outside API", method: http.MethodGet, path: "/api-assets/app.js", status: http.StatusNotFound},
	} {
		t.Run(tt.name, func(t *testing.T) {
			res := s.do(t, tt.method, tt.path, tt.body).Result()
			t.Cleanup(func() { _ = res.Body.Close() })
			assert.Equal(t, tt.status, res.StatusCode)
			assert.Equal(t, tt.cacheControl, res.Header.Get("Cache-Control"))
		})
	}
}

func TestMetricsAreNotOnThePublicRouter(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	assert.Equal(t, http.StatusNotFound, s.do(t, http.MethodGet, "/metrics", "").Code)
	assert.Contains(t, s.scrape(t), "homeganizr_http_requests_total")

	// The metrics listener serves /metrics and nothing else.
	h := newMetricsServer(t.Context(), s.metrics, testHTTPConfig()).Handler
	for _, target := range []string{"/", "/api/v1/health", "/mcp"} {
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, target, nil))
		assert.Equal(t, http.StatusNotFound, rec.Code, target)
	}
}

func TestInventedMethodsShareOneLabel(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	for _, m := range []string{"BREW", "FOO1", "FOO2", strings.Repeat("A", 4000)} {
		s.do(t, m, "/api/v1/health", "")
	}
	out := s.scrape(t)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="OTHER",route="unmatched",status="405"} 4`)
	assert.NotContains(t, out, "BREW")
	assert.NotContains(t, out, "AAAA")
}

func TestRequestsGetADeadlineAndAGeneratedID(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/v1/health", nil)
	req.Header.Set("X-Request-Id", "chosen-by-the-caller")
	rec := httptest.NewRecorder()
	s.public.ServeHTTP(rec, req)

	assert.Equal(t, http.StatusOK, rec.Code)
	assert.NotEqual(t, "chosen-by-the-caller", rec.Header().Get("X-Request-Id"))
	assert.NotEmpty(t, rec.Header().Get("X-Request-Id"))
	s.pinger.mu.Lock()
	defer s.pinger.mu.Unlock()
	require.True(t, s.pinger.hasDL, "the handler context carries the request timeout")
	assert.WithinDuration(t, time.Now().Add(2*time.Second), s.pinger.deadline, time.Second)
}

func TestBodyLimitOnThePublicRouter(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	rec := s.do(t, http.MethodPost, "/mcp", strings.Repeat("x", 2048))
	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
	assert.JSONEq(t, `{"code":"payload_too_large","message":"the request body is too large"}`, rec.Body.String())

	// An unknown length makes the batch probe encounter the streaming limit
	// while it is still looking for the first non-whitespace byte.
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/mcp", strings.NewReader(strings.Repeat(" ", 2048)))
	req.ContentLength = -1
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json, text/event-stream")
	rec = httptest.NewRecorder()
	s.public.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
	assert.JSONEq(t, `{"code":"payload_too_large","message":"the request body is too large"}`, rec.Body.String())
}

func TestMCPOrdinaryBodyLimitOnThePublicRouter(t *testing.T) {
	t.Parallel()
	const (
		limit        = sdk.DefaultMaxRequestBodyBytes
		parseError   = `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}`
		invalidError = `{"jsonrpc":"2.0","id":1,"error":{"code":-32600,"message":"invalid request"}}`
		tooLarge     = `{"code":"payload_too_large","message":"the request body is too large"}`
	)
	for _, tc := range []struct {
		name, prefix, suffix string
		size, status         int
		response             string
	}{
		{"malformed at limit", `{"jsonrpc":"2.0","method":"`, "", limit, http.StatusBadRequest, parseError},
		{"malformed over limit", `{"jsonrpc":"2.0","method":"`, "", limit + 1, http.StatusRequestEntityTooLarge, tooLarge},
		{"invalid envelope at limit", "", `{"id":1,"method":"ping"}`, limit, http.StatusBadRequest, invalidError},
		{"invalid envelope over limit", "", `{"id":1,"method":"ping"}`, limit + 1, http.StatusRequestEntityTooLarge, tooLarge},
		{"blank at limit", "", "", limit, http.StatusBadRequest, parseError},
		{"blank over limit", "", "", limit + 1, http.StatusRequestEntityTooLarge, tooLarge},
	} {
		t.Run(tc.name, func(t *testing.T) {
			body := tc.prefix + strings.Repeat(" ", tc.size-len(tc.prefix)-len(tc.suffix)) + tc.suffix
			for _, framing := range []string{"content length", "chunked"} {
				t.Run(framing, func(t *testing.T) {
					cfg := testHTTPConfig()
					cfg.MaxBodyBytes = 2 * limit
					s := newStack(t, cfg)
					ts := httptest.NewServer(s.public)
					defer ts.Close()

					req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, ts.URL+"/mcp", strings.NewReader(body))
					require.NoError(t, err)
					if framing == "chunked" {
						req.ContentLength = -1
					}
					req.Header.Set("Content-Type", "application/json")
					req.Header.Set("Accept", "application/json, text/event-stream")
					res, err := ts.Client().Do(req)
					require.NoError(t, err)
					defer func() { _ = res.Body.Close() }()
					answer, err := io.ReadAll(res.Body)
					require.NoError(t, err)
					assert.Equal(t, tc.status, res.StatusCode)
					assert.JSONEq(t, tc.response, string(answer))
					assert.Zero(t, s.pinger.calls())
					if tc.status == http.StatusRequestEntityTooLarge {
						require.Len(t, s.logs.AtLevel("WARN"), 1)
						assert.Equal(t, observability.RuleBodyTooLarge, s.logs.One("request refused").Str(observability.KeyRule))
					}
				})
			}
		})
	}
}

// Requests refused after routing (body limit, validation) are recorded under
// their route; only paths that match nothing are "unmatched".
func TestRefusedRequestsKeepTheirRouteLabel(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	assert.Equal(t, http.StatusRequestEntityTooLarge, s.do(t, http.MethodPost, "/mcp", strings.Repeat("x", 2048)).Code)
	assert.Equal(t, http.StatusMethodNotAllowed, s.do(t, http.MethodPost, "/api/v1/health", "").Code)
	rec := s.do(t, http.MethodGet, "/mcp/x", "")
	assert.Equal(t, http.StatusNotFound, rec.Code)
	assert.JSONEq(t, `{"code":"not_found","message":"no such path"}`, rec.Body.String())
	assert.Equal(t, http.StatusOK, s.do(t, http.MethodGet, "/api/v1/health", "").Code)

	out := s.scrape(t)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="POST",route="/mcp",status="413"} 1`)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="GET",route="unmatched",status="404"} 1`)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="GET",route="/api/v1/health",status="200"} 1`)
}

// An MCP tool call goes through the API pipeline inside the /mcp request: it
// must not add a request of its own to the HTTP metrics nor change the route.
func TestMCPCallsAreRecordedOnceUnderMCP(t *testing.T) {
	t.Parallel()
	cfg := testHTTPConfig()
	cfg.MaxBodyBytes = 64 << 10
	s := newStack(t, cfg)
	ts := httptest.NewServer(s.public)
	t.Cleanup(ts.Close)
	client := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil)
	session, err := client.Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL + "/mcp"}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })
	_, err = session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)

	out := s.scrape(t)
	assert.NotContains(t, out, `route="/api/v1/health"`)
	assert.NotContains(t, out, `route="/mcp/api/v1/health"`)
	assert.Contains(t, out, `route="/mcp"`)
}

// The MCP endpoint has to keep working through the whole stack: limits,
// deadline, request id. A panic inside a tool is recovered by the tool call
// itself (see mcp.Server.handler), since the SDK runs it on its own goroutine.
func TestMCPWorksThroughTheFullStack(t *testing.T) {
	t.Parallel()
	cfg := testHTTPConfig()
	cfg.MaxBodyBytes = 64 << 10
	s := newStack(t, cfg)
	ts := httptest.NewServer(s.public)
	t.Cleanup(ts.Close)

	client := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil)
	session, err := client.Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL + "/mcp"}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })

	call, err := session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.False(t, call.IsError)
	assert.Equal(t, map[string]any{"status": "ok", "version": "t", "minimum_app_version": appversion.Minimum, "recommended_app_version": appversion.Recommended}, call.StructuredContent)
}

// One /mcp request carries one call: a JSON-RPC batch is refused through the
// whole stack, in the standard Error shape, and recorded as a 400.
func TestMCPBatchesAreRefused(t *testing.T) {
	t.Parallel()
	call := `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_health"}}`
	for _, tc := range []struct{ name, header, value string }{
		{name: "valid headers"},
		{"wrong content type", "Content-Type", "text/plain"},
		{"wrong accept", "Accept", "application/json"},
		{"unsupported protocol version", "Mcp-Protocol-Version", "2025-01-01"},
		{"last event ID", "Last-Event-ID", ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := newStack(t, testHTTPConfig())
			req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/mcp", strings.NewReader(" \n["+call+"]"))
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Accept", "application/json, text/event-stream")
			if tc.header != "" {
				req.Header.Set(tc.header, tc.value)
			}
			rec := httptest.NewRecorder()
			s.public.ServeHTTP(rec, req)
			assert.Equal(t, http.StatusBadRequest, rec.Code)
			assert.JSONEq(t, `{"code":"invalid_request","message":"JSON-RPC batches are not supported: send one message per request"}`, rec.Body.String())
			assert.Contains(t, s.scrape(t), `homeganizr_http_requests_total{method="POST",route="/mcp",status="400"} 1`)
			assert.Zero(t, s.pinger.calls(), "no call of the batch ran")
			require.Len(t, s.logs.AtLevel("WARN"), 1)
			assert.Equal(t, "batch", s.logs.One("request refused").Str(observability.KeyRule))
		})
	}
}

func TestMCPUnknownMethodsLogOneRefusal(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		version string
		status  int
	}{
		{"2025-11-25", http.StatusBadRequest},
		{"2026-07-28", http.StatusNotFound},
	} {
		t.Run(tc.version, func(t *testing.T) {
			s := newStack(t, testHTTPConfig())
			const call = `{"jsonrpc":"2.0","id":"private-id","method":"example/private-method","params":{"label":"private-param"}}`
			req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/mcp", strings.NewReader(call))
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Accept", "application/json, text/event-stream")
			req.Header.Set("Mcp-Protocol-Version", tc.version)
			rec := httptest.NewRecorder()
			s.public.ServeHTTP(rec, req)
			assert.Equal(t, tc.status, rec.Code)
			warn := s.logs.One("request refused")
			require.Len(t, s.logs.AtLevel("WARN"), 1)
			assert.Equal(t, "WARN", warn.Level)
			assert.Equal(t, "mcp_transport", warn.Str(observability.KeyRule))
			assert.Equal(t, "method not found", warn.Str(observability.KeyReason))
			request := s.logs.One("request")
			assert.Equal(t, "INFO", request.Level)
			assert.Equal(t, float64(tc.status), request.Attrs[observability.KeyStatus])
			assert.Equal(t, float64(tc.status), warn.Attrs[observability.KeyStatus])
			assert.Equal(t, rec.Header().Get(observability.HeaderRequestID), warn.Str(observability.KeyRequestID))
			assert.Equal(t, request.Str(observability.KeyRequestID), warn.Str(observability.KeyRequestID))
			assert.NotContains(t, s.logs.Text(), "private-")
		})
	}
}

// A request that is in flight when shutdown starts must complete, not be
// cancelled with the root context.
func TestShutdownDrainsInFlightRequests(t *testing.T) {
	t.Parallel()
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	lctx, rec := logtest.Context(t, ctx)

	started, release := make(chan struct{}), make(chan struct{})
	var ctxErr error
	srv := newServer(ctx, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		close(started)
		<-release
		ctxErr = r.Context().Err()
		_, _ = io.WriteString(w, "finished")
	}), testHTTPConfig())
	var lc net.ListenConfig
	ln, err := lc.Listen(ctx, "tcp", "127.0.0.1:0")
	require.NoError(t, err)

	served := make(chan error, 1)
	go func() {
		served <- runServers(lctx, 5*time.Second, boundServer{name: "t", srv: srv, ln: ln})
	}()

	type result struct {
		body string
		err  error
	}
	got := make(chan result, 1)
	go func() {
		req, _ := http.NewRequestWithContext(context.WithoutCancel(ctx), http.MethodGet, "http://"+ln.Addr().String(), nil)
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			got <- result{err: err}
			return
		}
		defer func() { _ = resp.Body.Close() }()
		b, err := io.ReadAll(resp.Body)
		got <- result{string(b), err}
	}()

	<-started
	cancel() // the signal arrives while the request is being served
	// The window below starts once the shutdown has closed the listener, not
	// merely been asked for: a late start cannot pass for a drain.
	refused := net.Dialer{Timeout: time.Second}
	require.Eventually(t, func() bool {
		conn, err := refused.DialContext(t.Context(), "tcp", ln.Addr().String())
		if err != nil {
			return true
		}
		_ = conn.Close()
		return false
	}, 5*time.Second, 5*time.Millisecond, "the shutdown closed the listener")
	select {
	case err := <-served:
		t.Fatalf("shutdown finished before the request did: %v", err)
	case <-time.After(300 * time.Millisecond):
	}
	close(release)

	r := <-got
	require.NoError(t, r.err)
	assert.Equal(t, "finished", r.body)
	assert.NoError(t, ctxErr, "the request context was not cancelled by the signal")
	require.NoError(t, <-served)
	assert.Equal(t, "INFO", rec.One("shutdown started: draining in-flight requests").Level)
	assert.Equal(t, "t", rec.One("server stopped").Str(observability.KeyServer))
	assert.Empty(t, rec.AtLevel("WARN"))
	assert.Len(t, rec.Find("server goroutine started"), 1)
	assert.Len(t, rec.Find("server goroutine stopped"), 1)

	// New connections are refused afterwards.
	dialer := net.Dialer{Timeout: time.Second}
	conn, err := dialer.DialContext(t.Context(), "tcp", ln.Addr().String())
	if err == nil {
		_ = conn.Close()
	}
	assert.Error(t, err)
}

// A drain that runs out of time closes what is left, with a Warn: the
// shutdown is complete, not failed.
func TestShutdownForceClosesAfterTheTimeout(t *testing.T) {
	t.Parallel()
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	lctx, rec := logtest.Context(t, ctx)
	started := make(chan struct{})
	srv := newServer(ctx, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		close(started)
		time.Sleep(3 * time.Second)
	}), testHTTPConfig())
	var lc net.ListenConfig
	ln, err := lc.Listen(ctx, "tcp", "127.0.0.1:0")
	require.NoError(t, err)

	served := make(chan error, 1)
	go func() {
		served <- runServers(lctx, 200*time.Millisecond, boundServer{name: "t", srv: srv, ln: ln})
	}()
	go func() {
		req, _ := http.NewRequestWithContext(context.WithoutCancel(ctx), http.MethodGet, "http://"+ln.Addr().String(), nil)
		if resp, err := http.DefaultClient.Do(req); err == nil {
			_ = resp.Body.Close()
		}
	}()
	<-started
	cancel()
	select {
	case err := <-served:
		require.NoError(t, err)
	case <-time.After(2 * time.Second):
		t.Fatal("shutdown did not stop at its timeout")
	}
	warn := rec.One("shutdown timeout reached: closing the requests still running")
	assert.Equal(t, "WARN", warn.Level)
	assert.Equal(t, "t", warn.Str(observability.KeyServer))
	assert.Equal(t, "INFO", rec.One("server stopped").Level)
}

// One Info line per request, with the fields that identify it; the health
// check's at Debug, so that probes do not flood the log.
func TestEachRequestIsLoggedOnce(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	rec := s.do(t, http.MethodGet, "/api/v1/health", "")
	require.Equal(t, http.StatusOK, rec.Code)
	s.do(t, http.MethodGet, "/no/such/path?token=s3cr3t", "")

	lines := s.logs.Find("request")
	require.Len(t, lines, 2)
	health, unmatched := lines[0], lines[1]
	assert.Equal(t, "DEBUG", health.Level, "the health check is logged at Debug")
	assert.Equal(t, "GET", health.Str(observability.KeyMethod))
	assert.Equal(t, "/api/v1/health", health.Str(observability.KeyRoute))
	assert.InDelta(t, 200, health.Attrs[observability.KeyStatus], 0)
	assert.Contains(t, health.Attrs, observability.KeyDurationMS)
	assert.InDelta(t, rec.Body.Len(), health.Attrs[observability.KeyBytes], 0)
	assert.Equal(t, rec.Header().Get(observability.HeaderRequestID), health.Str(observability.KeyRequestID))

	assert.Equal(t, "INFO", unmatched.Level)
	assert.Equal(t, "unmatched", unmatched.Str(observability.KeyRoute), "never the raw path")
	assert.NotContains(t, s.logs.Text(), "/no/such/path")
	assert.NotContains(t, s.logs.Text(), "s3cr3t")

	// Below the request line: the query log, with the same request id.
	call := s.logs.One("repository call")
	assert.Equal(t, health.Str(observability.KeyRequestID), call.Str(observability.KeyRequestID))
}

// A refused request is one Warn where it is refused, naming the rule, never
// the rejected value or the body.
func TestARefusedRequestIsOneWarnWithoutTheValue(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/v1/health", strings.NewReader("password=hunter2"))
	req.Header.Set("Content-Type", "text/plain")
	rec := httptest.NewRecorder()
	s.public.ServeHTTP(rec, req)
	require.Equal(t, http.StatusUnsupportedMediaType, rec.Code)

	warns := s.logs.AtLevel("WARN")
	require.Len(t, warns, 1)
	assert.Equal(t, "request refused", warns[0].Message)
	assert.Equal(t, observability.RuleContentType, warns[0].Str(observability.KeyRule))
	assert.InDelta(t, 415, warns[0].Attrs[observability.KeyStatus], 0)
	assert.Equal(t, rec.Header().Get(observability.HeaderRequestID), warns[0].Str(observability.KeyRequestID))
	assert.NotContains(t, s.logs.Text(), "hunter2")
	assert.Empty(t, s.logs.AtLevel("ERROR"))
}

// A failure is logged once, at Error, where it is handled, with the error
// chain. The layers below return it without logging (the query log records
// it as an outcome at Debug).
func TestAFailingRequestIsLoggedAtErrorExactlyOnce(t *testing.T) {
	t.Parallel()
	s := newStackWith(t, testHTTPConfig(), &pinger{err: errors.New("connection refused")})
	rec := s.do(t, http.MethodGet, "/api/v1/health", "")
	require.Equal(t, http.StatusServiceUnavailable, rec.Code)

	errs := s.logs.AtLevel("ERROR")
	require.Len(t, errs, 1, s.logs.Text())
	assert.Equal(t, "health check failed", errs[0].Message)
	assert.Equal(t, "database ping: detail hidden", errs[0].Str(observability.KeyError), "our wrapping, not the library's message")
	assert.Equal(t, rec.Header().Get(observability.HeaderRequestID), errs[0].Str(observability.KeyRequestID))
	assert.Equal(t, "error", s.logs.One("repository call").Str(observability.KeyOutcome))
	assert.InDelta(t, 503, s.logs.One("request").Attrs[observability.KeyStatus], 0)
}

// An MCP tool call has a request id of its own, a Debug line at dispatch and
// an Info line when it completes; its arguments are never logged.
func TestMCPToolCallsAreLogged(t *testing.T) {
	t.Parallel()
	cfg := testHTTPConfig()
	cfg.MaxBodyBytes = 64 << 10
	s := newStack(t, cfg)
	ts := httptest.NewServer(s.public)
	t.Cleanup(ts.Close)
	client := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil)
	session, err := client.Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL + "/mcp"}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })

	_, err = session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	_, err = session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health", Arguments: map[string]any{"s3cr3t-name": "s3cr3t-value"}})
	require.NoError(t, err)

	assert.Equal(t, "INFO", s.logs.One("mcp session opened").Level)
	dispatched := s.logs.Find("mcp tool dispatched")
	require.Len(t, dispatched, 2)
	assert.Equal(t, "DEBUG", dispatched[0].Level)
	assert.Equal(t, "getHealth", dispatched[0].Str(observability.KeyOperation))

	calls := s.logs.Find("mcp tool call")
	require.Len(t, calls, 2)
	assert.Equal(t, "INFO", calls[0].Level)
	assert.Equal(t, "get_health", calls[0].Str(observability.KeyTool))
	assert.Equal(t, "ok", calls[0].Str(observability.KeyOutcome))
	assert.Equal(t, "invalid", calls[1].Str(observability.KeyOutcome))
	assert.NotEmpty(t, calls[0].Str(observability.KeyParentRequestID), "the HTTP request it arrived in")
	assert.NotEqual(t, calls[0].Str(observability.KeyParentRequestID), calls[0].Str(observability.KeyRequestID))
	assert.NotEqual(t, calls[0].Str(observability.KeyRequestID), calls[1].Str(observability.KeyRequestID))

	refused := s.logs.One("mcp tool refused")
	assert.Equal(t, "WARN", refused.Level)
	assert.Equal(t, "invalid_arguments", refused.Str(observability.KeyRule))
	assert.NotContains(t, s.logs.Text(), "s3cr3t")
	assert.Empty(t, s.logs.AtLevel("ERROR"))
}

// A panic that no middleware recovered, as one raised ahead of the
// recoverer, is reported by net/http through the server's ErrorLog. That
// line keeps the stack and never the panic value or the client's address.
func TestAPanicNobodyRecoveredLeavesNoValueInTheLog(t *testing.T) {
	t.Parallel()
	const marker = "SECRET-HOUSEHOLD-TITLE"
	for name, value := range map[string]any{
		"a string":                        marker,
		"an error":                        fmt.Errorf("task %q: %w", marker, errors.New(marker)),
		"a value that looks like a stack": "x\ngoroutine 1 [running]:\n" + marker,
	} {
		t.Run(name, func(t *testing.T) {
			ctx, rec := logtest.Context(t, t.Context())
			srv := newServer(ctx, http.HandlerFunc(func(http.ResponseWriter, *http.Request) { panic(value) }), testHTTPConfig())
			var lc net.ListenConfig
			ln, err := lc.Listen(ctx, "tcp", "127.0.0.1:0")
			require.NoError(t, err)
			go func() { _ = srv.Serve(ln) }()
			t.Cleanup(func() { _ = srv.Close() })

			req, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+ln.Addr().String(), nil)
			require.NoError(t, err)
			resp, err := http.DefaultClient.Do(req)
			if err == nil {
				_ = resp.Body.Close()
			}

			require.Eventually(t, func() bool { return len(rec.AtLevel("WARN")) > 0 }, 5*time.Second, 5*time.Millisecond)
			assert.NotContains(t, rec.Text(), marker, "nothing of the panic value reaches the log")
			assert.NotContains(t, rec.Text(), "127.0.0.1")
			warn := rec.AtLevel("WARN")[0]
			assert.Equal(t, "http: panic serving (value withheld)", strings.SplitN(warn.Message, "\n", 2)[0])
			assert.Contains(t, warn.Message, "TestAPanicNobodyRecoveredLeavesNoValueInTheLog", "the stack shows where it happened")
		})
	}
}
