package mcp

import (
	"context"
	"errors"
	"log/slog"
	"net/http/httptest"
	"testing"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

type stubHealth struct {
	err error
}

func (s stubHealth) Check(context.Context) (service.HealthStatus, error) {
	return service.HealthStatus{Version: "9.9.9"}, s.err
}

type denyTool string

func (d denyTool) ToolEnabled(_ context.Context, tool string) bool { return tool != string(d) }

type fixture struct {
	session *sdk.ClientSession
	reg     *prometheus.Registry
}

func start(t *testing.T, health stubHealth, policy ToolPolicy) fixture {
	t.Helper()
	reg := prometheus.NewRegistry()
	srv, err := New(Config{
		API:        handler.New(health),
		Policy:     policy,
		Logger:     slog.New(slog.DiscardHandler),
		Registerer: reg,
		Version:    "test",
	})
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
	require.Len(t, res.Tools, 1)
	tool := res.Tools[0]
	assert.Equal(t, "get_health", tool.Name)
	assert.Contains(t, tool.Description, "Health check")
	assert.Contains(t, tool.Description, "pings the database")
	require.NotNil(t, tool.Annotations)
	assert.True(t, tool.Annotations.ReadOnlyHint)

	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.False(t, call.IsError)
	assert.Equal(t, map[string]any{"status": "ok", "version": "9.9.9"}, call.StructuredContent)
	require.Len(t, call.Content, 1)
	text, ok := call.Content[0].(*sdk.TextContent)
	require.True(t, ok)
	assert.JSONEq(t, `{"status":"ok","version":"9.9.9"}`, text.Text)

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

	assert.Empty(t, toolNames(t, f.session))

	call, err := f.session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	sc, ok := call.StructuredContent.(map[string]any)
	require.True(t, ok)
	assert.Equal(t, "tool_disabled", sc["code"])
	assert.Equal(t, 1.0, count(t, f, "get_health", "disabled"))
}

func TestAllowAllByDefault(t *testing.T) {
	f := start(t, stubHealth{}, nil)
	assert.Equal(t, []string{"get_health"}, toolNames(t, f.session))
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
