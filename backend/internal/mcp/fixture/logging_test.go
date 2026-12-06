package fixture_test

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// A refused request logs one Warn, where it is refused, with the rule and
// the field, over HTTP and over MCP alike; the rejected value, the body and
// the schema never reach the log.
func TestRefusalsAreOneWarnWithTheRuleAndTheFieldOnly(t *testing.T) {
	cases := []struct {
		name, method, target, body string
		status                     int
		rule, field                string
	}{
		{"schema rule", http.MethodPost, "/things", `{"name":"s3cr3t-too-long-name"}`, 400, "maxLength", "/name"},
		{"inexact key", http.MethodPost, "/things", `{"NAME":"s3cr3t"}`, 400, "exact_key", "/name"},
		{"duplicate key", http.MethodPost, "/things", `{"name":"a","name":"s3cr3t"}`, 400, "duplicate_key", ""},
		{"unreadable query parameter", http.MethodGet, "/things?tag=a&limit=s3cr3t", "", 400, "parameter", "limit"},
		{"query parameter rule", http.MethodGet, "/things?tag=s3cr3t&limit=987654", "", 400, "maximum", "limit"},
		{"path parameter", http.MethodGet, "/things/s3cr3t", "", 400, "parameter", "thingId"},
		{"unknown route", http.MethodGet, "/s3cr3t", "", 404, observability.RuleUnknownRoute, ""},
		{"wrong method", http.MethodPatch, "/things", "", 405, observability.RuleMethodNotAllowed, ""},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			e := start(t)
			rec := e.http(t, tc.method, tc.target, tc.body)
			require.Equal(t, tc.status, rec.Code, rec.Body.String())

			warns := e.logs.AtLevel("WARN")
			require.Len(t, warns, 1, e.logs.Text())
			assert.Equal(t, "request refused", warns[0].Message)
			assert.Equal(t, tc.rule, warns[0].Str(observability.KeyRule))
			assert.Equal(t, tc.field, warns[0].Str(observability.KeyField))
			assert.InDelta(t, tc.status, warns[0].Attrs[observability.KeyStatus], 0)
			assert.NotContains(t, e.logs.Text(), "s3cr3t")
			assert.NotContains(t, e.logs.Text(), "987654")
			assert.NotContains(t, e.logs.Text(), "maxLength\":10", "never the schema")
			assert.Empty(t, e.logs.AtLevel("ERROR"))
		})
	}
}

func TestA415IsAWarn(t *testing.T) {
	e := start(t)
	req := e.http(t, http.MethodPost, "/things", "")
	require.Equal(t, http.StatusBadRequest, req.Code, "no body at all: the contract requires one")
	e = start(t)
	e.logs.Lines()
	r := e.httpWithType(t, http.MethodPost, "/things", "name=s3cr3t", "application/x-www-form-urlencoded")
	require.Equal(t, http.StatusUnsupportedMediaType, r.Code)
	assert.Equal(t, observability.RuleContentType, e.logs.One("request refused").Str(observability.KeyRule))
	assert.NotContains(t, e.logs.Text(), "s3cr3t")
}

// Over MCP: the same Warn from the pipeline, then the call's Info line with
// outcome invalid; the arguments are never logged.
func TestAnMCPCallRefusedByThePipelineIsLogged(t *testing.T) {
	e := start(t)
	res := e.call(t, "create_thing", `{"body":{"name":"s3cr3t-too-long-name"}}`)
	assert.Equal(t, "invalid_arguments", errorCode(t, res))

	warn := e.logs.One("request refused")
	assert.Equal(t, "maxLength", warn.Str(observability.KeyRule))
	call := e.logs.One("mcp tool call")
	assert.Equal(t, "INFO", call.Level)
	assert.Equal(t, "create_thing", call.Str(observability.KeyTool))
	assert.Equal(t, "invalid", call.Str(observability.KeyOutcome))
	assert.Equal(t, call.Str(observability.KeyRequestID), warn.Str(observability.KeyRequestID), "the refusal carries the call's request id")
	assert.NotContains(t, e.logs.Text(), "s3cr3t")
}

func TestToolListingIsDebug(t *testing.T) {
	e := start(t)
	_, err := e.session.ListTools(t.Context(), nil)
	require.NoError(t, err)
	line := e.logs.One("mcp tools listed")
	assert.Equal(t, "DEBUG", line.Level)
	assert.InDelta(t, 0, line.Attrs["hidden"], 0)
}
