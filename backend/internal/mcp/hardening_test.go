package mcp

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/modelcontextprotocol/go-sdk/jsonrpc"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// A contract mcpgen would refuse: GET /tokens/{tokenId} is a tool, and its
// static sibling GET /tokens/all is kept off MCP.
const tokensSpec = `openapi: 3.0.3
info: {title: T, version: "1"}
paths:
  /tokens/{tokenId}:
    get:
      operationId: getToken
      parameters:
        - {name: tokenId, in: path, required: true, schema: {type: string}}
      responses: {"200": {description: ok}}
  /tokens/all:
    get:
      operationId: exportAllTokens
      x-mcp: false
      responses: {"200": {description: ok}}
`

var getToken = Tool{
	Name:        "get_token",
	OperationID: "getToken",
	InputSchema: `{"type":"object","properties":{"tokenId":{"type":"string"}},"required":["tokenId"]}`,
	Method:      http.MethodGet,
	Path:        "/tokens/{tokenId}",
	PathParams:  []string{"tokenId"},
}

// A path argument equal to a static sibling's segment must not reach the
// sibling: the pipeline refuses a request that routes to another operation
// than the tool's own.
func TestAToolReachesOnlyItsOwnOperation(t *testing.T) {
	doc, err := openapi3.NewLoader().LoadFromData([]byte(tokensSpec))
	require.NoError(t, err)
	var reached []string
	answer := func(name string) http.HandlerFunc {
		return func(w http.ResponseWriter, _ *http.Request) {
			reached = append(reached, name)
			w.Header().Set("Content-Type", "application/json")
			_, _ = w.Write([]byte(`{"op":"` + name + `"}`))
		}
	}
	h, err := api.NewPipeline(doc, api.PipelineConfig{MaxBodyBytes: 1024}, func(m api.Mount) {
		m.Router.With(m.RouteMiddlewares...).Get("/tokens/{tokenId}", answer("getToken"))
		m.Router.With(m.RouteMiddlewares...).Get("/tokens/all", answer("exportAllTokens"))
	})
	require.NoError(t, err)
	srv, err := New(Config{API: h, Tools: []Tool{getToken}, Logger: logtest.Discard()})
	require.NoError(t, err)

	call := func(id string) *sdk.CallToolResult {
		t.Helper()
		res, err := srv.handler(getToken)(t.Context(), &sdk.CallToolRequest{Params: &sdk.CallToolParamsRaw{
			Name: getToken.Name, Arguments: json.RawMessage(`{"tokenId":` + id + `}`),
		}})
		require.NoError(t, err)
		return res
	}

	res := call(`"t1"`)
	require.False(t, res.IsError)
	assert.Equal(t, []string{"getToken"}, reached)

	res = call(`"all"`)
	assert.True(t, res.IsError)
	assert.Contains(t, text(t, res), "invalid_arguments")
	assert.Equal(t, []string{"getToken"}, reached, "the call reached another operation")

	// Escaped, "/" and "%" included: the value stays one segment of this
	// operation and cannot add any.
	for _, id := range []string{`"x/all"`, `"a%6cl"`, `"../all"`} {
		res = call(id)
		assert.False(t, res.IsError, id)
	}
	assert.Equal(t, []string{"getToken", "getToken", "getToken", "getToken"}, reached)
	// An empty value would build another path.
	res = call(`""`)
	assert.True(t, res.IsError)
	assert.Len(t, reached, 4)

	// Over HTTP the static route is an ordinary route.
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/tokens/all", nil))
	assert.Equal(t, http.StatusOK, rec.Code)
	assert.Equal(t, "exportAllTokens", reached[len(reached)-1])
}

func text(t *testing.T, res *sdk.CallToolResult) string {
	t.Helper()
	require.Len(t, res.Content, 1)
	tc, ok := res.Content[0].(*sdk.TextContent)
	require.True(t, ok)
	return tc.Text
}

func TestEveryToolNamesItsOperation(t *testing.T) {
	_, err := New(Config{API: http.NotFoundHandler(), Tools: []Tool{{Name: "x", InputSchema: `{"type":"object"}`}}})
	require.Error(t, err)
	for _, tool := range generatedTools() {
		assert.NotEmpty(t, tool.OperationID, tool.Name)
	}
}

func post(t *testing.T, url, body string, headers ...http.Header) (*http.Response, string) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, url, strings.NewReader(body))
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json, text/event-stream")
	for _, header := range headers {
		for name, values := range header {
			req.Header[name] = values
		}
	}
	res, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	return res, string(b)
}

func healthServer(t *testing.T, policy ToolPolicy, metrics *observability.Metrics) string {
	t.Helper()
	h, err := api.NewHandler(handler.New(stubHealth{}, nil, nil, nil), api.PipelineConfig{MaxBodyBytes: 1 << 20})
	require.NoError(t, err)
	cfg := Config{API: h, Policy: policy, Logger: logtest.Discard()}
	if metrics != nil {
		cfg.RecordPanic = metrics.RecordPanic
	}
	srv, err := New(cfg)
	require.NoError(t, err)
	ts := httptest.NewServer(srv.Handler())
	t.Cleanup(ts.Close)
	return ts.URL + "/mcp"
}

const healthCall = `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_health"}}`

// One HTTP request is one call: a JSON-RPC batch is refused before the SDK
// runs any of it.
func TestBatchesAreRefused(t *testing.T) {
	url := healthServer(t, nil, nil)
	for _, body := range []string{"[" + healthCall + "," + healthCall + "]", " \n\t[" + healthCall + "]"} {
		res, answer := post(t, url, body)
		assert.Equal(t, http.StatusBadRequest, res.StatusCode)
		assert.Equal(t, "application/json", res.Header.Get("Content-Type"))
		assert.JSONEq(t, `{"code":"invalid_request","message":"JSON-RPC batches are not supported: send one message per request"}`, answer)
	}

	res, answer := post(t, url, "  "+healthCall)
	assert.Equal(t, http.StatusOK, res.StatusCode, answer)
	assert.Contains(t, answer, `"status":"ok"`)
}

// The SDK's own transport refusals are in the standard Error shape and quote
// nothing from the request.
func TestTransportRefusalsUseTheErrorShape(t *testing.T) {
	url := healthServer(t, nil, nil)

	req, err := http.NewRequestWithContext(t.Context(), http.MethodDelete, url, nil)
	require.NoError(t, err)
	del, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	b, err := io.ReadAll(del.Body)
	require.NoError(t, err)
	_ = del.Body.Close()
	assert.Equal(t, http.StatusMethodNotAllowed, del.StatusCode)
	assert.Equal(t, "application/json", del.Header.Get("Content-Type"))
	assert.JSONEq(t, `{"code":"method_not_allowed","message":"this method is not allowed on this path"}`, string(b))
}

func TestMalformedMessagesGetJSONRPCErrors(t *testing.T) {
	logger, logs := logtest.New(t)
	srv, err := New(Config{API: http.NotFoundHandler(), Logger: logger})
	require.NoError(t, err)
	ts := httptest.NewServer(i18n.Middleware(srv.Handler()))
	defer ts.Close()

	for _, tc := range []struct {
		name, body, id string
		code           int
	}{
		{"truncated JSON", `{"jsonrpc":"2.0","id":1,"method":"SECRET`, "null", jsonrpc.CodeParseError},
		{"trailing value", `{"jsonrpc":"2.0","id":1,"method":"ping"} {}`, "null", jsonrpc.CodeParseError},
		{"invalid UTF-8", "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\",\"params\":{\"label\":\"caf\xe9\"}}", "null", jsonrpc.CodeParseError},
		{"whitespace", " \t\r\n", "null", jsonrpc.CodeParseError},
		{"scalar", "42", "null", jsonrpc.CodeInvalidRequest},
		{"missing version", `{"id":"a","method":"ping"}`, `"a"`, jsonrpc.CodeInvalidRequest},
		{"wrong version", `{"jsonrpc":"1.0","method":"ping"}`, "null", jsonrpc.CodeInvalidRequest},
		{"missing method", `{"jsonrpc":"2.0","id":9007199254740993}`, "9007199254740993", jsonrpc.CodeInvalidRequest},
		{"invalid method", `{"jsonrpc":"2.0","id":0,"method":false}`, "0", jsonrpc.CodeInvalidRequest},
		{"null method", `{"jsonrpc":"2.0","id":0,"method":null}`, "0", jsonrpc.CodeInvalidRequest},
		{"invalid ID", `{"jsonrpc":"2.0","id":{},"method":"ping"}`, "null", jsonrpc.CodeInvalidRequest},
		{"null ID", `{"jsonrpc":"2.0","id":null,"method":"ping"}`, "null", jsonrpc.CodeInvalidRequest},
		{"invalid params shape", `{"jsonrpc":"2.0","id":2,"method":"ping","params":true}`, "2", jsonrpc.CodeInvalidRequest},
	} {
		t.Run(tc.name, func(t *testing.T) {
			res, answer := post(t, ts.URL+"/mcp", tc.body, http.Header{"Accept-Language": {"fr"}})
			assertRPCError(t, res, answer, http.StatusBadRequest, tc.code, tc.id)
		})
	}
	assert.Len(t, logs.Find("request refused"), 13)
	assert.NotContains(t, logs.Text(), "SECRET")
}

func TestUnknownMethodsKeepStatusAndID(t *testing.T) {
	url := healthServer(t, nil, nil)

	for _, tc := range []struct {
		name, version string
		status        int
	}{
		{"default", "", http.StatusBadRequest},
		{"legacy", "2025-11-25", http.StatusBadRequest},
		{"current", "2026-07-28", http.StatusNotFound},
	} {
		t.Run(tc.name, func(t *testing.T) {
			for _, id := range []string{`"call-a"`, "9007199254740993", "1.5"} {
				body := `{"jsonrpc":"2.0","id":` + id + `,"method":"example/unknown"}`
				res, answer := post(t, url, body, http.Header{"Mcp-Protocol-Version": {tc.version}})
				assertRPCError(t, res, answer, tc.status, jsonrpc.CodeMethodNotFound, id)
			}
		})
	}

	res, answer := post(t, url, `{"jsonrpc":"2.0","method":"notifications/initialized"}`)
	assert.Equal(t, http.StatusAccepted, res.StatusCode)
	assert.Empty(t, answer)
}

func TestMethodPreflightRefusalsGetJSONRPCErrors(t *testing.T) {
	url := healthServer(t, nil, nil)
	for _, tc := range []struct {
		name, body, id string
	}{
		{"required params missing", `{"jsonrpc":"2.0","id":9007199254740993,"method":"tools/call"}`, "9007199254740993"},
		{"notification with ID", `{"jsonrpc":"2.0","id":"notice","method":"notifications/initialized"}`, `"notice"`},
		{"call without ID", `{"jsonrpc":"2.0","method":"ping"}`, "null"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			for _, version := range []string{"2025-11-25", "2026-07-28"} {
				res, answer := post(t, url, tc.body, http.Header{"Mcp-Protocol-Version": {version}})
				assertRPCError(t, res, answer, http.StatusBadRequest, jsonrpc.CodeInvalidRequest, tc.id)
			}
		})
	}

	res, answer := post(t, url, `{"jsonrpc":"2.0","method":"example/unknown"}`)
	assert.Equal(t, http.StatusBadRequest, res.StatusCode)
	assert.JSONEq(t, `{"code":"invalid_request","message":"the request is not a valid MCP request"}`, answer)

	res, answer = post(t, url, `{"jsonrpc":"2.0","id":1,"result":{}}`)
	assert.Equal(t, http.StatusAccepted, res.StatusCode)
	assert.Empty(t, answer)
}

func assertRPCError(t *testing.T, res *http.Response, answer string, status, code int, id string) {
	t.Helper()
	assert.Equal(t, status, res.StatusCode)
	assert.Equal(t, "application/json", res.Header.Get("Content-Type"))
	msg := map[int]string{
		jsonrpc.CodeParseError: "parse error", jsonrpc.CodeInvalidRequest: "invalid request",
		jsonrpc.CodeMethodNotFound: "method not found",
	}
	assert.JSONEq(t, fmt.Sprintf(`{"jsonrpc":"2.0","id":%s,"error":{"code":%d,"message":%q}}`, id, code, msg[code]), answer)
	// JSONEq decodes numbers as floating point. Check the ID on the wire too.
	var envelope struct {
		ID json.RawMessage `json:"id"`
	}
	require.NoError(t, json.Unmarshal([]byte(answer), &envelope))
	assert.Equal(t, id, string(envelope.ID))
}

func TestPOSTTransportRefusalsTakePrecedence(t *testing.T) {
	url := healthServer(t, nil, nil)
	for _, tc := range []struct {
		name   string
		header http.Header
		status int
		code   string
	}{
		{"content type", http.Header{"Content-Type": {"text/plain"}}, http.StatusUnsupportedMediaType, "unsupported_media_type"},
		{"accept", http.Header{"Accept": {"application/json"}}, http.StatusBadRequest, "invalid_request"},
		{"protocol version", http.Header{"Mcp-Protocol-Version": {"2025-01-01"}}, http.StatusBadRequest, "invalid_request"},
		{"last event ID", http.Header{"Last-Event-Id": {""}}, http.StatusBadRequest, "invalid_request"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			res, answer := post(t, url, "{", tc.header)
			assert.Equal(t, tc.status, res.StatusCode)
			assert.Contains(t, answer, `"code":"`+tc.code+`"`)
			assert.NotContains(t, answer, `"jsonrpc"`)
		})
	}

	res, answer := post(t, url, "")
	assert.Equal(t, http.StatusBadRequest, res.StatusCode)
	assert.Contains(t, answer, `"code":"invalid_request"`)
	assert.NotContains(t, answer, `"jsonrpc"`)

	// The SDK also emits its own JSON-RPC transport negotiation errors.
	res, answer = post(t, url, `{"jsonrpc":"2.0","id":1,"method":"ping"}`,
		http.Header{"Mcp-Protocol-Version": {"2026-07-28"}})
	assert.Equal(t, http.StatusBadRequest, res.StatusCode)
	assert.Contains(t, answer, `"code":-32602`)
	assert.Contains(t, answer, "io.modelcontextprotocol/protocolVersion")
}

type panickingPolicy struct{}

func (panickingPolicy) ToolEnabled(context.Context, string) (bool, error) { panic("policy boom") }

// A panic in any MCP method, not only in a tool call, fails that request and
// not the process (before the fix, tools/list here took the test binary down).
func TestAPanicInAnyMethodIsRecovered(t *testing.T) {
	metrics := observability.NewMetrics()
	url := healthServer(t, panickingPolicy{}, metrics)

	res, answer := post(t, url, `{"jsonrpc":"2.0","id":1,"method":"tools/list"}`)
	assert.Equal(t, http.StatusOK, res.StatusCode)
	var msg struct {
		Error *struct {
			Code    int             `json:"code"`
			Message string          `json:"message"`
			Data    json.RawMessage `json:"data"`
		} `json:"error"`
	}
	require.NoError(t, json.Unmarshal([]byte(answer), &msg), answer)
	require.NotNil(t, msg.Error, answer)
	assert.Equal(t, -32603, msg.Error.Code)
	assert.Equal(t, "internal error", msg.Error.Message)
	assert.JSONEq(t, `{"code":"internal","message":"internal error"}`, string(msg.Error.Data))
	assert.NotContains(t, answer, "boom")
	assert.Contains(t, scrape(t, metrics), "homeganizr_http_panics_total 1")

	// tools/call with the same policy: recovered by the tool handler, once.
	_, answer = post(t, url, healthCall)
	assert.Contains(t, answer, `\"code\":\"internal\"`)
	assert.Contains(t, scrape(t, metrics), "homeganizr_http_panics_total 2")
}

// JSON-RPC errors the SDK writes (bad params, unknown methods, unknown tools)
// carry fixed text: the SDK's own messages quote the caller's input.
func TestJSONRPCErrorsQuoteNothing(t *testing.T) {
	url := healthServer(t, nil, nil)
	for _, body := range []string{
		`{"jsonrpc":"2.0","id":1,"method":"tools/call","params":"SECRET123"}`,
		`{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"SECRET123"}}`,
		`{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_health","arguments":"SECRET123"}}`,
		`{"jsonrpc":"2.0","id":1,"method":"SECRET123/nope"}`,
		`{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_health","arguments":{"SECRET123":1}}}`,
		`{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":3,"SECRET123":1}}`,
	} {
		res, answer := post(t, url, body)
		assert.NotContains(t, answer, "SECRET123", body)
		_ = res
	}
}

func TestJSONRPCErrorsKeepCodeAndIDAndGetFixedText(t *testing.T) {
	url := healthServer(t, nil, nil)
	_, answer := post(t, url, `{"jsonrpc":"2.0","id":"abc","method":"tools/call","params":{"name":"SECRET123"}}`)
	assert.JSONEq(t, `{"jsonrpc":"2.0","id":"abc","error":{"code":-32602,"message":"invalid params"}}`, answer)
	// A tool result passes through untouched.
	_, answer = post(t, url, healthCall)
	assert.Contains(t, answer, `"status":"ok"`)
}
