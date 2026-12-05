package main

import (
	"context"
	"io"
	"log/slog"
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

	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

type pinger struct {
	mu       sync.Mutex
	deadline time.Time
	hasDL    bool
	pings    int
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
	return nil
}

func testHTTPConfig() config.HTTPConfig {
	return config.HTTPConfig{
		ReadHeaderTimeout: time.Second, ReadTimeout: 5 * time.Second, WriteTimeout: 5 * time.Second,
		IdleTimeout: time.Minute, RequestTimeout: 2 * time.Second, ShutdownTimeout: 5 * time.Second,
		MaxHeaderBytes: 64 << 10, MaxBodyBytes: 1024,
	}
}

type stack struct {
	public  http.Handler
	metrics *observability.Metrics
	pinger  *pinger
}

func newStack(t *testing.T, cfg config.HTTPConfig) stack {
	t.Helper()
	logger := slog.New(slog.DiscardHandler)
	m := observability.NewMetrics()
	p := &pinger{}
	h := handler.New(service.NewHealthService(p, "t"))
	apiHandler, srv, err := newAPI(h, m, cfg, logger, "t")
	require.NoError(t, err)
	return stack{public: newPublicHandler(apiHandler, srv, m, cfg, logger), metrics: m, pinger: p}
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

func TestMetricsAreNotOnThePublicRouter(t *testing.T) {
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
	s := newStack(t, testHTTPConfig())
	rec := s.do(t, http.MethodPost, "/mcp", strings.Repeat("x", 2048))
	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
	assert.JSONEq(t, `{"code":"payload_too_large","message":"the request body is too large"}`, rec.Body.String())
}

// Requests refused after routing (body limit, validation) are recorded under
// their route; only paths that match nothing are "unmatched".
func TestRefusedRequestsKeepTheirRouteLabel(t *testing.T) {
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
	assert.Equal(t, map[string]any{"status": "ok", "version": "t"}, call.StructuredContent)
}

// One /mcp request carries one call: a JSON-RPC batch is refused through the
// whole stack, in the standard Error shape, and recorded as a 400.
func TestMCPBatchesAreRefused(t *testing.T) {
	s := newStack(t, testHTTPConfig())
	call := `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_health"}}`
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/mcp", strings.NewReader("["+call+","+call+"]"))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json, text/event-stream")
	rec := httptest.NewRecorder()
	s.public.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusBadRequest, rec.Code)
	assert.JSONEq(t, `{"code":"invalid_request","message":"JSON-RPC batches are not supported: send one message per request"}`, rec.Body.String())
	assert.Contains(t, s.scrape(t), `homeganizr_http_requests_total{method="POST",route="/mcp",status="400"} 1`)
	assert.Zero(t, s.pinger.calls(), "no call of the batch ran")
}

// A request that is in flight when shutdown starts must complete, not be
// cancelled with the root context.
func TestShutdownDrainsInFlightRequests(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()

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
		served <- runServers(ctx, slog.New(slog.DiscardHandler), 5*time.Second, boundServer{name: "t", srv: srv, ln: ln})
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

	// New connections are refused afterwards.
	dialer := net.Dialer{Timeout: time.Second}
	conn, err := dialer.DialContext(t.Context(), "tcp", ln.Addr().String())
	if err == nil {
		_ = conn.Close()
	}
	assert.Error(t, err)
}

func TestShutdownForceClosesAfterTheTimeout(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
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
		served <- runServers(ctx, slog.New(slog.DiscardHandler), 200*time.Millisecond, boundServer{name: "t", srv: srv, ln: ln})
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
		assert.Error(t, err, "a drain that ran out of time is reported")
	case <-time.After(2 * time.Second):
		t.Fatal("shutdown did not stop at its timeout")
	}
}
