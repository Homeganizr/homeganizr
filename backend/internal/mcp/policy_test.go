package mcp

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
)

// reasoned refuses one tool with a code of its own, fails for another, and
// counts its scopes.
type reasoned struct {
	scopes *atomic.Int32
}

type scopeKey struct{}

func (r reasoned) ToolEnabled(ctx context.Context, tool string) (bool, error) {
	code, _, err := r.ToolRefusal(ctx, tool)
	return code == "" && err == nil, err
}

func (r reasoned) ToolRefusal(ctx context.Context, tool string) (string, i18n.MessageID, error) {
	if ctx.Value(scopeKey{}) == nil {
		return "", "", errors.New("asked outside a scope")
	}
	switch tool {
	case "get_health":
		return "agent_access_off", i18n.ErrorAgentAccessOff, nil
	case "get_now", "list_tasks":
		return "", "", errors.New("settings unavailable")
	}
	return "", "", nil
}

func (r reasoned) Scope(ctx context.Context) context.Context {
	r.scopes.Add(1)
	return context.WithValue(ctx, scopeKey{}, true)
}

// A policy that says why gives its own code and message to a refused call;
// one that fails refuses with unavailable (not tool_disabled: nothing says
// the tool is off) and is logged at Error, once per request however many
// tools it failed for. Every tools/list and every call asks within a scope
// of its own.
func TestAReasonedPolicyGivesItsRefusal(t *testing.T) {
	h, err := api.NewHandler(handler.New(stubHealth{}, nil, nil, nil), api.PipelineConfig{MaxBodyBytes: 1 << 20})
	require.NoError(t, err)
	logger, logs := logtest.New(t)
	scopes := &atomic.Int32{}
	srv, err := New(Config{API: h, Policy: reasoned{scopes: scopes}, Logger: logger, Registerer: prometheus.NewRegistry(), Version: "t"})
	require.NoError(t, err)
	ts := httptest.NewServer(srv.Handler())
	t.Cleanup(ts.Close)
	session, err := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil).
		Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })

	names := toolNames(t, session)
	assert.NotContains(t, names, "get_health")
	assert.NotContains(t, names, "get_now")
	assert.NotContains(t, names, "list_tasks")
	assert.Contains(t, names, "get_me")
	assert.Equal(t, int32(1), scopes.Load(), "one scope for the whole list")
	assert.Len(t, logs.Find("mcp tool policy failed"), 1, "one line for the whole list")

	call, err := session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_health"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	assert.Equal(t, map[string]any{"code": "agent_access_off", "message": i18n.Render(i18n.English, i18n.ErrorAgentAccessOff, nil)}, call.StructuredContent)

	call, err = session.CallTool(t.Context(), &sdk.CallToolParams{Name: "get_now"})
	require.NoError(t, err)
	assert.True(t, call.IsError)
	assert.Equal(t, map[string]any{"code": "unavailable", "message": i18n.Render(i18n.English, i18n.ErrorToolCheckUnavailable, nil)}, call.StructuredContent)
	failed := logs.Find("mcp tool policy failed")
	require.Len(t, failed, 2)
	assert.Equal(t, "ERROR", failed[1].Level)
	assert.Equal(t, "get_now", failed[1].Str("tool"))
	assert.Equal(t, int32(3), scopes.Load())
}

// The gate runs before any MCP message is read, and can answer for the
// endpoint.
func TestTheGateWrapsTheEndpoint(t *testing.T) {
	h, err := api.NewHandler(handler.New(stubHealth{}, nil, nil, nil), api.PipelineConfig{MaxBodyBytes: 1 << 20})
	require.NoError(t, err)
	srv, err := New(Config{API: h, Logger: logtest.Discard(), Version: "t", Gate: func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Header.Get("Authorization") != "" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			next.ServeHTTP(w, r)
		})
	}})
	require.NoError(t, err)
	rec := httptest.NewRecorder()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", strings.NewReader(`not even json`))
	req.Header.Set("Authorization", "Bearer x")
	srv.Handler().ServeHTTP(rec, req)
	assert.Equal(t, http.StatusUnauthorized, rec.Code)
}
