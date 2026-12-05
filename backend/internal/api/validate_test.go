package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

const spec = `openapi: 3.0.3
info: {title: T, version: "1"}
servers: [{url: /}]
paths:
  /things:
    get:
      operationId: listThings
      parameters:
        - {name: limit, in: query, required: true, schema: {type: integer, minimum: 1}}
      responses: {"204": {description: ok}}
    post:
      operationId: createThing
      requestBody:
        required: true
        content:
          application/json:
            schema:
              type: object
              required: [name]
              properties: {name: {type: string}}
      responses: {"204": {description: ok}}
`

func serve(t *testing.T, method, target, body string) (int, gen.Error) {
	t.Helper()
	doc, err := openapi3.NewLoader().LoadFromData([]byte(spec))
	require.NoError(t, err)
	reached := false
	h := ValidatorFor(doc, "/metrics", "/mcp")(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		reached = true
		w.WriteHeader(http.StatusNoContent)
	}))

	req := httptest.NewRequestWithContext(t.Context(), method, target, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)

	if rec.Code == http.StatusNoContent {
		assert.True(t, reached)
		return rec.Code, gen.Error{}
	}
	assert.False(t, reached, "a rejected request must not reach the handler")
	assert.Equal(t, "application/json", rec.Header().Get("Content-Type"))
	var e gen.Error
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e), rec.Body.String())
	return rec.Code, e
}

func TestValidRequestsPass(t *testing.T) {
	code, _ := serve(t, http.MethodGet, "/things?limit=3", "")
	assert.Equal(t, http.StatusNoContent, code)
	code, _ = serve(t, http.MethodPost, "/things", `{"name":"lamp"}`)
	assert.Equal(t, http.StatusNoContent, code)
}

func TestPathsOutsideTheContractAreNotValidated(t *testing.T) {
	for _, path := range []string{"/metrics", "/mcp", "/mcp/anything"} {
		code, _ := serve(t, http.MethodPost, path, "")
		assert.Equal(t, http.StatusNoContent, code, path)
	}
	code, _ := serve(t, http.MethodGet, "/mcpx", "")
	assert.Equal(t, http.StatusNotFound, code)
}

func TestInvalidRequestsGetTheErrorSchema(t *testing.T) {
	tests := []struct {
		name         string
		method, path string
		body         string
		status       int
		code         string
	}{
		{"missing required query parameter", http.MethodGet, "/things", "", 400, "invalid_request"},
		{"query parameter of the wrong type", http.MethodGet, "/things?limit=abc", "", 400, "invalid_request"},
		{"query parameter out of range", http.MethodGet, "/things?limit=0", "", 400, "invalid_request"},
		{"body missing a required field", http.MethodPost, "/things", `{}`, 400, "invalid_request"},
		{"body that is not JSON", http.MethodPost, "/things", `{nope`, 400, "invalid_request"},
		{"missing body", http.MethodPost, "/things", ``, 400, "invalid_request"},
		{"unknown path", http.MethodGet, "/nothing", "", 404, "not_found"},
		{"method not in the contract", http.MethodDelete, "/things", "", 405, "method_not_allowed"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			status, e := serve(t, tt.method, tt.path, tt.body)
			assert.Equal(t, tt.status, status)
			assert.Equal(t, tt.code, e.Code)
			assert.NotEmpty(t, e.Message)
		})
	}
}

func TestValidatorForTheRealContract(t *testing.T) {
	v, err := Validator()
	require.NoError(t, err)
	h := v(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) }))

	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/v1/health", nil))
	assert.Equal(t, http.StatusNoContent, rec.Code)

	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/v1/health", nil))
	assert.Equal(t, http.StatusMethodNotAllowed, rec.Code)
	assert.JSONEq(t, `{"code":"method_not_allowed","message":"`+jsonMessage(t, rec.Body.Bytes())+`"}`, rec.Body.String())
}

func jsonMessage(t *testing.T, b []byte) string {
	t.Helper()
	var e gen.Error
	require.NoError(t, json.Unmarshal(b, &e))
	return e.Message
}
