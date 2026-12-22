package mcp

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

const panicMarker = "SECRET-HOUSEHOLD-TITLE"

// panicValues are what a panic can carry: text, and an error whose message
// holds household content.
func panicValues() map[string]struct {
	value    any
	wantType string
} {
	return map[string]struct {
		value    any
		wantType string
	}{
		"a string": {panicMarker, "string"},
		"an error": {fmt.Errorf("task %q: %w", panicMarker, errors.New(panicMarker)), "*fmt.wrapError"},
	}
}

type panickingWith struct {
	gen.StrictServerInterface
	value any
}

func (p panickingWith) GetHealth(context.Context, gen.GetHealthRequestObject) (gen.GetHealthResponseObject, error) {
	panic(p.value)
}

type panickingPolicyWith struct{ value any }

func (p panickingPolicyWith) ToolEnabled(context.Context, string) (bool, error) { panic(p.value) }

// A panic in a tool call is logged with its type and stack, never its value.
func TestAToolPanicLeavesNoValueInTheLog(t *testing.T) {
	for name, tc := range panicValues() {
		t.Run(name, func(t *testing.T) {
			h, err := api.NewHandler(panickingWith{value: tc.value}, api.PipelineConfig{MaxBodyBytes: 1 << 20})
			require.NoError(t, err)
			logger, logs := logtest.New(t)
			srv, err := New(Config{API: h, Logger: logger})
			require.NoError(t, err)
			tool := healthTool(t)
			res, err := srv.handler(tool)(t.Context(), &sdk.CallToolRequest{Params: &sdk.CallToolParamsRaw{Name: tool.Name}})
			require.NoError(t, err)
			assert.True(t, res.IsError)

			assert.NotContains(t, logs.Text(), panicMarker)
			errs := logs.AtLevel("ERROR")
			require.Len(t, errs, 1)
			assert.Equal(t, tc.wantType, errs[0].Str(observability.KeyPanicType))
			assert.Contains(t, errs[0].Str(observability.KeyStack), "panickingWith.GetHealth")
		})
	}
}

// A panic in another method (here the policy, asked by tools/list) is
// recovered by the method middleware, which logs it the same way.
func TestAMethodPanicLeavesNoValueInTheLog(t *testing.T) {
	for name, tc := range panicValues() {
		t.Run(name, func(t *testing.T) {
			h, err := api.NewHandler(handler.New(stubHealth{}, nil, nil, nil), api.PipelineConfig{MaxBodyBytes: 1 << 20})
			require.NoError(t, err)
			logger, logs := logtest.New(t)
			srv, err := New(Config{API: h, Policy: panickingPolicyWith{value: tc.value}, Logger: logger})
			require.NoError(t, err)
			ts := httptest.NewServer(srv.Handler())
			t.Cleanup(ts.Close)

			res, answer := post(t, ts.URL+"/mcp", `{"jsonrpc":"2.0","id":1,"method":"tools/list"}`)
			assert.Equal(t, http.StatusOK, res.StatusCode)
			assert.NotContains(t, answer, panicMarker)

			assert.NotContains(t, logs.Text(), panicMarker)
			errs := logs.AtLevel("ERROR")
			require.Len(t, errs, 1)
			assert.Equal(t, tc.wantType, errs[0].Str(observability.KeyPanicType))
			assert.True(t, strings.Contains(errs[0].Str(observability.KeyStack), "panickingPolicyWith.ToolEnabled"), errs[0].Str(observability.KeyStack))
		})
	}
}
