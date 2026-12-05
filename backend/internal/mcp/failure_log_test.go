package mcp

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/modelcontextprotocol/go-sdk/jsonrpc"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

func runMethod(t *testing.T, err error) *logtest.Recorder {
	t.Helper()
	logger, rec := logtest.New(t)
	srv := &Server{logger: logger}
	next := func(context.Context, string, sdk.Request) (sdk.Result, error) { return nil, err }
	ctx := observability.WithLogger(t.Context(), logger)
	_, got := srv.logMethod(next)(ctx, "tools/call", nil)
	require.ErrorIs(t, got, err)
	return rec
}

// An internal error is a failure, not a refusal: one Error line.
func TestAnInternalMethodErrorIsAFailure(t *testing.T) {
	for _, err := range []error{
		&jsonrpc.Error{Code: jsonrpc.CodeInternalError, Message: "boom"},
		errors.New("handler broke"),
	} {
		rec := runMethod(t, err)
		line := rec.One("mcp method failed")
		assert.Equal(t, "ERROR", line.Level)
		assert.Equal(t, "tools/call", line.Str(keyMCPMethod))
		assert.InDelta(t, jsonrpc.CodeInternalError, line.Attrs[keyRPCCode], 0)
		assert.Empty(t, rec.Find("mcp request refused"))
	}
}

// A refusal (an unknown tool, invalid params) stays a Warn.
func TestARefusedMethodIsAWarn(t *testing.T) {
	for _, code := range []int64{jsonrpc.CodeInvalidParams, jsonrpc.CodeMethodNotFound} {
		rec := runMethod(t, &jsonrpc.Error{Code: code, Message: "quoted request"})
		line := rec.One("mcp request refused")
		assert.Equal(t, "WARN", line.Level)
		assert.Empty(t, rec.AtLevel("ERROR"))
		assert.NotContains(t, rec.Text(), "quoted request")
	}
}

// The SDK logs a transport failure itself, at Error, through this server's
// logger; that line cannot be removed, so ours is only a Debug line: the
// failure is logged at Error once.
func TestATransportFailureIsNotLoggedTwiceAtError(t *testing.T) {
	logger, rec := logtest.NewAt(t, slog.LevelDebug)
	h := standardErrors(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		http.Error(w, "failed to connect", http.StatusInternalServerError)
	}))
	req := httptest.NewRequestWithContext(observability.WithLogger(t.Context(), logger), http.MethodPost, "/mcp", nil)
	res := httptest.NewRecorder()
	h.ServeHTTP(res, req)

	assert.Equal(t, http.StatusInternalServerError, res.Code)
	assert.Equal(t, "DEBUG", rec.One("mcp transport failed").Level)
	assert.Empty(t, rec.AtLevel("ERROR"))
}
