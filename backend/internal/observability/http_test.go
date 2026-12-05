package observability_test

import (
	"bytes"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

func TestMiddlewareLogsAndCounts(t *testing.T) {
	var buf bytes.Buffer
	logger := slog.New(slog.NewJSONHandler(&buf, nil))
	m := observability.NewMetrics()
	r := chi.NewRouter()
	r.Use(m.Middleware(logger))
	r.Get("/items/{id}", func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusTeapot) })

	r.ServeHTTP(httptest.NewRecorder(), httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/items/42", nil))

	assert.Contains(t, buf.String(), `"route":"/items/{id}"`)
	assert.Contains(t, buf.String(), `"status":418`)
	rec := httptest.NewRecorder()
	m.Handler().ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/metrics", nil))
	assert.Contains(t, rec.Body.String(), `homeganizr_http_requests_total{method="GET",route="/items/{id}",status="418"} 1`)
}

func scrape(t *testing.T, m *observability.Metrics) string {
	t.Helper()
	rec := httptest.NewRecorder()
	m.Handler().ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/metrics", nil))
	return rec.Body.String()
}

func TestMethodLabelIsFromAFixedSet(t *testing.T) {
	var buf bytes.Buffer
	m := observability.NewMetrics()
	r := chi.NewRouter()
	r.Use(m.Middleware(slog.New(slog.NewJSONHandler(&buf, nil))))
	r.Get("/x", func(http.ResponseWriter, *http.Request) {})

	for _, method := range []string{"BREW", "M1", "M2", strings.Repeat("A", 8000), "get"} {
		r.ServeHTTP(httptest.NewRecorder(), httptest.NewRequestWithContext(t.Context(), method, "/x", nil))
	}
	r.ServeHTTP(httptest.NewRecorder(), httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/x", nil))

	out := scrape(t, m)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="OTHER",route="unmatched",status="405"} 5`)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="GET",route="/x",status="200"} 1`)
	assert.NotContains(t, out, "BREW")
	assert.NotContains(t, out, "AAAA")
	assert.NotContains(t, buf.String(), "AAAA", "the log line is bounded too")
}

func TestMethodLabel(t *testing.T) {
	for _, ok := range []string{"GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"} {
		assert.Equal(t, ok, observability.MethodLabel(ok))
	}
	assert.Equal(t, "OTHER", observability.MethodLabel("PROPFIND"))
	assert.Equal(t, "OTHER", observability.MethodLabel(""))
}

func TestRequestIDIgnoresTheIncomingHeader(t *testing.T) {
	var buf bytes.Buffer
	m := observability.NewMetrics()
	var seen string
	h := observability.RequestID(m.Middleware(slog.New(slog.NewJSONHandler(&buf, nil)))(
		http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { seen = observability.RequestIDFrom(r.Context()) })))

	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/x", nil)
	req.Header.Set("X-Request-Id", `forged","household_id":"h2`)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)

	assert.NotContains(t, buf.String(), "forged")
	assert.NotEqual(t, "forged", seen)
	require.NoError(t, uuid.Validate(seen))
	assert.Equal(t, seen, rec.Header().Get("X-Request-Id"))
	assert.Contains(t, buf.String(), `"request_id":"`+seen+`"`)
}

func TestPanicIsLoggedCountedAndAnswered(t *testing.T) {
	var buf bytes.Buffer
	m := observability.NewMetrics()
	r := chi.NewRouter()
	r.Use(observability.RequestID, m.Middleware(slog.New(slog.NewJSONHandler(&buf, nil))), m.Recoverer())
	r.Get("/boom", func(http.ResponseWriter, *http.Request) { panic("secret internal detail") })

	rec := httptest.NewRecorder()
	r.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/boom", nil))

	assert.Equal(t, http.StatusInternalServerError, rec.Code)
	assert.NotContains(t, rec.Body.String(), "secret")
	assert.JSONEq(t, `{"code":"internal","message":"internal error"}`, rec.Body.String())
	assert.Contains(t, buf.String(), `"msg":"panic in handler"`)
	assert.Contains(t, buf.String(), `secret internal detail`)
	assert.Contains(t, buf.String(), `"msg":"request"`, "the request line is still written")
	assert.Contains(t, buf.String(), `"status":500`)
	out := scrape(t, m)
	assert.Contains(t, out, `homeganizr_http_requests_total{method="GET",route="/boom",status="500"} 1`)
	assert.Contains(t, out, "homeganizr_http_panics_total 1")
}
