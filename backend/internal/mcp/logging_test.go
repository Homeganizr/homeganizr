package mcp

import (
	"encoding/json"
	"slices"
	"testing"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// callDirect runs the get_health tool's handler for impl under policy,
// with the given raw arguments, and returns what was logged.
func callDirect(t *testing.T, impl handler.HealthChecker, policy ToolPolicy, args string) (*sdk.CallToolResult, *logtest.Recorder) {
	t.Helper()
	h, err := api.NewHandler(handler.New(impl, nil, nil, nil), api.PipelineConfig{MaxBodyBytes: 1 << 20})
	require.NoError(t, err)
	logger, rec := logtest.New(t)
	srv, err := New(Config{API: h, Policy: policy, Logger: logger})
	require.NoError(t, err)
	tool := healthTool(t)
	params := &sdk.CallToolParamsRaw{Name: tool.Name}
	if args != "" {
		params.Arguments = json.RawMessage(args)
	}
	res, err := srv.handler(tool)(t.Context(), &sdk.CallToolRequest{Params: params})
	require.NoError(t, err)
	return res, rec
}

// healthTool is the generated get_health tool, whatever its place in the list.
func healthTool(t *testing.T) Tool {
	t.Helper()
	tools := generatedTools()
	i := slices.IndexFunc(tools, func(tool Tool) bool { return tool.Name == "get_health" })
	require.GreaterOrEqual(t, i, 0)
	return tools[i]
}

func TestADisabledToolIsAWarn(t *testing.T) {
	_, rec := callDirect(t, stubHealth{}, denyTool("get_health"), "")
	warn := rec.One("mcp tool refused")
	assert.Equal(t, "WARN", warn.Level)
	assert.Equal(t, "tool_disabled", warn.Str(observability.KeyRule))
	assert.Equal(t, "get_health", warn.Str(observability.KeyTool))
	assert.Equal(t, "disabled", rec.One("mcp tool call").Str(observability.KeyOutcome))
	assert.Empty(t, rec.AtLevel("ERROR"))
}

// A policy that cannot be read refuses the tool, and the failure is an
// Error, logged once, where it is handled.
func TestAFailingPolicyIsOneError(t *testing.T) {
	_, rec := callDirect(t, stubHealth{}, failingPolicy{}, "")
	errs := rec.AtLevel("ERROR")
	require.Len(t, errs, 1)
	assert.Equal(t, "mcp tool policy failed", errs[0].Message)
	assert.Equal(t, "detail hidden", errs[0].Str(observability.KeyError), "an error text this module did not write is hidden")
}

func TestInvalidArgumentsAreAWarnWithoutTheirValue(t *testing.T) {
	_, rec := callDirect(t, stubHealth{}, nil, `{"s3cr3t-name":"s3cr3t-value"}`)
	warn := rec.One("mcp tool refused")
	assert.Equal(t, "invalid_arguments", warn.Str(observability.KeyRule))
	assert.Equal(t, "invalid", rec.One("mcp tool call").Str(observability.KeyOutcome))
	assert.NotContains(t, rec.Text(), "s3cr3t")
}

// Each call has its own request id, its dispatch at Debug, its completion
// at Info; without an enclosing request there is no parent.
func TestACallHasItsOwnRequestID(t *testing.T) {
	_, rec := callDirect(t, stubHealth{}, nil, "")
	dispatched := rec.One("mcp tool dispatched")
	call := rec.One("mcp tool call")
	assert.Equal(t, "DEBUG", dispatched.Level)
	assert.Equal(t, "getHealth", dispatched.Str(observability.KeyOperation))
	assert.Equal(t, "INFO", call.Level)
	assert.NotEmpty(t, call.Str(observability.KeyRequestID))
	assert.Equal(t, dispatched.Str(observability.KeyRequestID), call.Str(observability.KeyRequestID))
	assert.Contains(t, call.Attrs, observability.KeyDurationMS)
}
