package mcp

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"testing"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/appversion"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

type stubHealth struct {
	err error
}

func (s stubHealth) Check(context.Context) (service.HealthStatus, error) {
	return service.HealthStatus{Version: "9.9.9"}, s.err
}

type denyTool string

func (d denyTool) ToolEnabled(_ context.Context, tool string) (bool, error) {
	return tool != string(d), nil
}

type failingPolicy struct{}

func (failingPolicy) ToolEnabled(context.Context, string) (bool, error) {
	return true, errors.New("settings unavailable")
}

type fixture struct {
	session *sdk.ClientSession
	reg     *prometheus.Registry
}

func start(t *testing.T, health stubHealth, policy ToolPolicy) fixture {
	t.Helper()
	return startAPI(t, handler.New(health, nil, nil, nil), policy, nil)
}

// startAPI serves the real contract's tools over the real pipeline for impl.
func startAPI(t *testing.T, impl gen.StrictServerInterface, policy ToolPolicy, metrics *observability.Metrics, strict ...api.StrictMiddleware) fixture {
	t.Helper()
	reg := prometheus.NewRegistry()
	h, err := api.NewHandler(impl, api.PipelineConfig{MaxBodyBytes: 1 << 20, Strict: strict})
	require.NoError(t, err)
	cfg := Config{
		API:        h,
		Policy:     policy,
		Logger:     logtest.Discard(),
		Registerer: reg,
		Version:    "test",
	}
	if metrics != nil {
		cfg.RecordPanic = metrics.RecordPanic
	}
	srv, err := New(cfg)
	require.NoError(t, err)
	ts := httptest.NewServer(srv.Handler())
	t.Cleanup(ts.Close)

	client := sdk.NewClient(&sdk.Implementation{Name: "test-client", Version: "0"}, nil)
	session, err := client.Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })
	return fixture{session: session, reg: reg}
}

func toolNames(t *testing.T, s *sdk.ClientSession) []string {
	t.Helper()
	res, err := s.ListTools(t.Context(), nil)
	require.NoError(t, err)
	names := make([]string, 0, len(res.Tools))
	for _, tool := range res.Tools {
		names = append(names, tool.Name)
	}
	return names
}

func TestListAndCallHealth(t *testing.T) {
	f := start(t, stubHealth{}, nil)

	res, err := f.session.ListTools(t.Context(), nil)
	require.NoError(t, err)
	i := slices.IndexFunc(res.Tools, func(tool *sdk.Tool) bool { return tool.Name == "get_health" })
	require.GreaterOrEqual(t, i, 0)
	tool := res.Tools[i]
	assert.Contains(t, tool.Description, "Health check")
	assert.Contains(t, tool.Description, "pings the database")
	require.NotNil(t, tool.Annotations)
	assert.True(t, tool.Annotations.ReadOnlyHint)

	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.False(t, call.IsError)
	assert.Equal(t, map[string]any{"status": "ok", "version": "9.9.9", "minimum_app_version": appversion.Minimum, "recommended_app_version": appversion.Recommended}, call.StructuredContent)
	require.Len(t, call.Content, 1)
	text, ok := call.Content[0].(*sdk.TextContent)
	require.True(t, ok)
	assert.JSONEq(t, `{"status":"ok","version":"9.9.9","minimum_app_version":"`+appversion.Minimum+`","recommended_app_version":"`+appversion.Recommended+`"}`, text.Text)

	assert.Equal(t, 1.0, count(t, f, "get_health", "ok"))
}

func TestNon2xxIsAToolErrorWithTheErrorSchema(t *testing.T) {
	f := start(t, stubHealth{err: errors.New("db down")}, nil)

	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	assert.Equal(t, map[string]any{"code": "unavailable", "message": "a dependency is unavailable"}, call.StructuredContent)
	assert.Equal(t, 1.0, count(t, f, "get_health", "error"))
}

func TestInvalidArgumentsAreAToolError(t *testing.T) {
	f := start(t, stubHealth{}, nil)

	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{
		Name:      "get_health",
		Arguments: map[string]any{"unexpected": true},
	})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	sc, ok := call.StructuredContent.(map[string]any)
	require.True(t, ok)
	assert.Equal(t, "invalid_arguments", sc["code"])
	assert.Equal(t, 1.0, count(t, f, "get_health", "invalid"))
}

func TestPolicyHidesAndRefusesTools(t *testing.T) {
	f := start(t, stubHealth{}, denyTool("get_health"))

	assert.NotContains(t, toolNames(t, f.session), "get_health")

	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	sc, ok := call.StructuredContent.(map[string]any)
	require.True(t, ok)
	assert.Equal(t, "tool_disabled", sc["code"])
	assert.Equal(t, 1.0, count(t, f, "get_health", "disabled"))
}

func TestAPolicyErrorRefuses(t *testing.T) {
	f := start(t, stubHealth{}, failingPolicy{})
	assert.Empty(t, toolNames(t, f.session))
	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	assert.Equal(t, "unavailable", call.StructuredContent.(map[string]any)["code"], "a failure, not a tool switched off")
	assert.Equal(t, 1.0, count(t, f, "get_health", "error"))
}

type panicking struct{ gen.StrictServerInterface } // only GetHealth is served

func (panicking) GetHealth(context.Context, gen.GetHealthRequestObject) (gen.GetHealthResponseObject, error) {
	panic("boom")
}

// The SDK runs tool handlers on its own goroutine, where the HTTP recoverer
// cannot reach. A panic in a handler must fail the call, not kill the process
// (before the fix this test took the whole test binary down), and be counted
// in the same panic counter as HTTP.
func TestAPanicFailsTheCallNotTheProcess(t *testing.T) {
	metrics := observability.NewMetrics()
	f := startAPI(t, panicking{}, nil, metrics)

	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	assert.Equal(t, map[string]any{"code": "internal", "message": "internal error"}, call.StructuredContent)
	assert.Equal(t, 1.0, count(t, f, "get_health", "error"))
	assert.Contains(t, scrape(t, metrics), "homeganizr_http_panics_total 1")

	// The server still answers.
	call, err = f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	assert.Contains(t, scrape(t, metrics), "homeganizr_http_panics_total 2")
}

func TestAPanicIsLoggedWithItsStack(t *testing.T) {
	h, err := api.NewHandler(panicking{}, api.PipelineConfig{MaxBodyBytes: 1 << 20})
	require.NoError(t, err)
	logger, logs := logtest.New(t)
	srv, err := New(Config{API: h, Logger: logger})
	require.NoError(t, err)
	tool := healthTool(t)
	res, err := srv.handler(tool)(t.Context(), &sdk.CallToolRequest{Params: &sdk.CallToolParamsRaw{Name: tool.Name}})
	require.NoError(t, err)
	assert.True(t, res.IsError)
	errs := logs.AtLevel("ERROR")
	require.Len(t, errs, 1, "the panic is logged once")
	assert.Equal(t, "panic in handler", errs[0].Message)
	assert.Contains(t, errs[0].Str(observability.KeyStack), "panicking.GetHealth", "the stack shows where it happened")
	assert.Equal(t, "error", logs.One("mcp tool call").Str(observability.KeyOutcome))
}

func scrape(t *testing.T, m *observability.Metrics) string {
	t.Helper()
	rec := httptest.NewRecorder()
	m.Handler().ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/metrics", nil))
	return rec.Body.String()
}

// A strict middleware registered on the pipeline runs for MCP calls, with the
// operation name, exactly as for HTTP.
func TestStrictMiddlewaresRunForTools(t *testing.T) {
	var ops []string
	seen := func(next api.StrictHandler, op string) api.StrictHandler {
		return func(ctx context.Context, w http.ResponseWriter, r *http.Request, req any) (any, error) {
			ops = append(ops, op)
			return next(ctx, w, r, req)
		}
	}
	f := startAPI(t, handler.New(stubHealth{}, nil, nil, nil), nil, nil, seen)
	_, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.Equal(t, []string{"GetHealth"}, ops)
}

func TestAllowAllByDefault(t *testing.T) {
	f := start(t, stubHealth{}, nil)
	assert.Equal(t, []string{"change_item_quantity", "complete_occurrence", "create_item", "create_place", "create_task", "delete_item", "delete_place", "delete_task", "discard_occurrence", "get_health", "get_item", "get_me", "get_now", "get_task", "get_upcoming", "list_expiring_items", "list_items", "list_low_items", "list_members", "list_places", "list_tasks", "move_item", "move_place", "pause_task", "preview_schedule", "remove_item_picture", "remove_place_picture", "rename_place", "reorder_places", "resume_task", "search_things", "set_item_picture", "set_place_picture", "set_step_ticked", "undo_occurrence", "update_item", "update_me", "update_my_profile", "update_task"}, toolNames(t, f.session))
}

func TestUnknownToolIsAProtocolError(t *testing.T) {
	f := start(t, stubHealth{}, nil)
	_, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "no_such_tool"})
	require.Error(t, err)

	// A caller-chosen tool name must never become a metric label value.
	families, gerr := f.reg.Gather()
	require.NoError(t, gerr)
	for _, fam := range families {
		for _, m := range fam.GetMetric() {
			for _, l := range m.GetLabel() {
				assert.NotEqual(t, "no_such_tool", l.GetValue())
			}
		}
	}
}

// count reads one series of the tool-call counter from the registry.
func count(t *testing.T, f fixture, tool, outcome string) float64 {
	t.Helper()
	families, err := f.reg.Gather()
	require.NoError(t, err)
	for _, fam := range families {
		if fam.GetName() != "homeganizr_mcp_tool_calls_total" {
			continue
		}
		for _, m := range fam.GetMetric() {
			labels := map[string]string{}
			for _, l := range m.GetLabel() {
				labels[l.GetName()] = l.GetValue()
			}
			if labels["tool"] == tool && labels["outcome"] == outcome {
				return m.GetCounter().GetValue()
			}
		}
	}
	return 0
}
