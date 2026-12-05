package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode"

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
        - {name: q, in: query, schema: {type: string, maxLength: 5}}
      responses: {"204": {description: ok}}
    post:
      operationId: createThing
      requestBody:
        required: true
        content:
          application/json:
            schema: {$ref: "#/components/schemas/Thing"}
      responses: {"204": {description: ok}}
components:
  schemas:
    Thing:
      allOf:
        - type: object
          required: [name]
          properties:
            name: {type: string, maxLength: 5}
            role: {type: string, enum: [member]}
        - type: object
          properties:
            parts: {type: array, items: {$ref: "#/components/schemas/Part"}}
            labels: {type: object, additionalProperties: {$ref: "#/components/schemas/Part"}}
    Part:
      type: object
      properties:
        size: {type: integer, maximum: 3}
`

// serve runs a request through the pipeline for the test contract, with the
// routes registered by hand the way generated code registers them.
func serve(t *testing.T, method, target, body string) (int, gen.Error) {
	t.Helper()
	return serveAs(t, method, target, body, "application/json")
}

// serveAs is serve with the request's Content-Type given ("" sets none).
func serveAs(t *testing.T, method, target, body, contentType string) (int, gen.Error) {
	t.Helper()
	doc, err := openapi3.NewLoader().LoadFromData([]byte(spec))
	require.NoError(t, err)
	reached := false
	ok := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		reached = true
		w.WriteHeader(http.StatusNoContent)
	})
	h, err := NewPipeline(doc, PipelineConfig{MaxBodyBytes: 1024}, func(m Mount) {
		m.Router.With(m.RouteMiddlewares...).Get("/things", ok)
		m.Router.With(m.RouteMiddlewares...).Post("/things", ok)
	})
	require.NoError(t, err)

	req := httptest.NewRequestWithContext(t.Context(), method, target, strings.NewReader(body))
	if body != "" && contentType != "" {
		req.Header.Set("Content-Type", contentType)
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
	for _, tc := range []struct{ method, target, body string }{
		{http.MethodGet, "/things?limit=3&q=abc", ""},
		{http.MethodPost, "/things", `{"name":"lamp"}`},
		{http.MethodPost, "/things", `{"name":"lamp","role":"member","parts":[{"size":1}],"labels":{"Any-Key":{"size":2}}}`},
	} {
		code, e := serve(t, tc.method, tc.target, tc.body)
		assert.Equal(t, http.StatusNoContent, code, e.Message)
	}
}

// The API takes JSON request bodies only: a form body is read a second time
// by generated handlers, past what the validator checked.
func TestNonJSONBodiesAreRefused(t *testing.T) {
	for _, ct := range []string{"application/x-www-form-urlencoded", "multipart/form-data; boundary=x", "text/plain", "application/xml", "application/jsonx", "json", "application/json;;"} {
		code, e := serveAs(t, http.MethodPost, "/things?role=owner", "name=ok&role=member", ct)
		assert.Equal(t, http.StatusUnsupportedMediaType, code, ct)
		assert.Equal(t, "unsupported_media_type", e.Code, ct)
		assert.Equal(t, "the request body must be JSON (Content-Type: application/json)", e.Message, ct)
	}
	for _, ct := range []string{"application/json", "Application/JSON; charset=utf-8"} {
		code, e := serveAs(t, http.MethodPost, "/things", `{"name":"lamp"}`, ct)
		assert.Equal(t, http.StatusNoContent, code, ct+" "+e.Message)
	}
	// No body: the content type does not matter.
	code, e := serveAs(t, http.MethodGet, "/things?limit=3", "", "")
	assert.Equal(t, http.StatusNoContent, code, e.Message)
}

func TestInvalidRequestsGetTheErrorSchema(t *testing.T) {
	tests := []struct {
		name         string
		method, path string
		body         string
		status       int
		code         string
		message      string
	}{
		{"missing required query parameter", http.MethodGet, "/things", "", 400, "invalid_request", `query parameter "limit" is required`},
		{"query parameter of the wrong type", http.MethodGet, "/things?limit=abc", "", 400, "invalid_request", `query parameter "limit"`},
		{"query parameter out of range", http.MethodGet, "/things?limit=0", "", 400, "invalid_request", `query parameter "limit" does not satisfy "minimum"`},
		{"body missing a required field", http.MethodPost, "/things", `{}`, 400, "invalid_request", `the request body field "/name" does not satisfy "required"`},
		{"body that is not JSON", http.MethodPost, "/things", `{nope`, 400, "invalid_request", "the request body"},
		{"missing body", http.MethodPost, "/things", ``, 400, "invalid_request", "the request body is required"},
		{"unknown path", http.MethodGet, "/nothing", "", 404, "not_found", "no such path"},
		{"method not in the contract", http.MethodDelete, "/things", "", 405, "method_not_allowed", "this method is not allowed on this path"},
		{"body too large", http.MethodPost, "/things", `{"name":"` + strings.Repeat("x", 2000) + `"}`, 413, "payload_too_large", "the request body is too large"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			status, e := serve(t, tt.method, tt.path, tt.body)
			assert.Equal(t, tt.status, status)
			assert.Equal(t, tt.code, e.Code)
			assert.Contains(t, e.Message, tt.message)
		})
	}
}

// A validation error says which field broke which rule: never the schema,
// never the rejected value.
func TestValidationErrorsDoNotEchoTheValueOrTheSchema(t *testing.T) {
	for _, tc := range []struct{ name, method, target, body, want string }{
		{"query", http.MethodGet, "/things?limit=1&q=SECRETVALUE123", "", `query parameter "q" does not satisfy "maxLength"`},
		{"body", http.MethodPost, "/things", `{"name":"SECRET-hunter2"}`, `the request body field "/name" does not satisfy "maxLength"`},
		{"enum", http.MethodPost, "/things", `{"name":"a","role":"SECRET-owner"}`, `the request body field "/role" does not satisfy "enum"`},
		{"nested", http.MethodPost, "/things", `{"name":"a","parts":[{"size":99}]}`, `the request body field "/parts/0/size" does not satisfy "maximum"`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			status, e := serve(t, tc.method, tc.target, tc.body)
			assert.Equal(t, http.StatusBadRequest, status)
			assert.Equal(t, tc.want, e.Message)
			assert.NotContains(t, e.Message, "SECRET")
			assert.NotContains(t, e.Message, "Schema")
			assert.NotContains(t, e.Message, "99")
		})
	}
}

// Go's JSON decoder matches property names case-insensitively, the last
// match winning; the validator does not. A differently cased key must not
// carry an unvalidated value past it.
func TestDifferentlyCasedPropertiesAreRefused(t *testing.T) {
	for _, tc := range []struct{ name, body, field string }{
		{"top level", `{"name":"ok","NAME":"WAY-TOO-LONG-bypasses-maxLength"}`, "/name"},
		{"alone", `{"name":"ok","Role":"owner"}`, "/role"},
		{"from another allOf branch", `{"name":"ok","Parts":[]}`, "/parts"},
		{"inside an array", `{"name":"ok","parts":[{"Size":99}]}`, "/parts/0/size"},
		{"inside a map value", `{"name":"ok","labels":{"SECRET-key":{"SIZE":99}}}`, "/labels/*/size"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			status, e := serve(t, http.MethodPost, "/things", tc.body)
			assert.Equal(t, http.StatusBadRequest, status)
			assert.Equal(t, "invalid_request", e.Code)
			assert.Equal(t, `the request body field "`+tc.field+`" must be spelled exactly as in the contract`, e.Message)
			assert.NotContains(t, e.Message, "WAY-TOO-LONG")
			assert.NotContains(t, e.Message, "SECRET")
		})
	}
}

// An answer names only what the contract names: a key the client chose (of
// an additionalProperties map) is "*", and property names are escaped as
// JSON pointer tokens.
func TestErrorPointersNameOnlyTheContract(t *testing.T) {
	status, e := serve(t, http.MethodPost, "/things", `{"name":"a","labels":{"SECRET-key":{"size":99}}}`)
	assert.Equal(t, http.StatusBadRequest, status)
	assert.Equal(t, `the request body field "/labels/*/size" does not satisfy "maximum"`, e.Message)

	odd := &openapi3.Schema{Properties: openapi3.Schemas{"a/b~c": {Value: &openapi3.Schema{
		Items: &openapi3.SchemaRef{Value: &openapi3.Schema{}},
	}}}}
	assert.Equal(t, "/a~1b~0c/0", contractPointer(odd, []string{"a/b~c", "0"}))
	assert.Equal(t, "/*/*", contractPointer(odd, []string{"SECRET", "x"}))
	assert.Equal(t, "/a~1b~0c", inexactKey(map[string]any{"A/B~C": 1}, []*openapi3.Schema{odd}, ""))
}

func objectSchema(names ...string) *openapi3.Schema {
	props := openapi3.Schemas{}
	for _, n := range names {
		props[n] = &openapi3.SchemaRef{Value: &openapi3.Schema{}}
	}
	return &openapi3.Schema{Properties: props}
}

func TestLooseMatchIsWiderThanEveryDecoder(t *testing.T) {
	for _, pair := range [][2]string{
		{"name", "NAME"}, {"kind", "\u212aind"}, {"size", "\u017fize"}, {"na_me", "name"}, {"na-me", "NAME"}, {"id", "\u0130d"},
		{"name", "na_me"}, {"na-me", "n_a_m_e"}, {"Straße", "STRASSE"[:4] + "\u00dfe"},
	} {
		got := looseMatch([]*openapi3.Schema{objectSchema(pair[0])}, pair[1])
		assert.Equal(t, pair[0], got, pair)
	}
	for _, key := range []string{"names", "nam", "", "other"} {
		assert.Empty(t, looseMatch([]*openapi3.Schema{objectSchema("name")}, key), key)
	}
	// Ties go to the smallest name, whatever the map order.
	assert.Equal(t, "Ab", looseMatch([]*openapi3.Schema{objectSchema("ab", "Ab", "aB")}, "AB"))
}

// The folded index must catch everything the pairwise test it replaced did.
func TestLooseMatchAgreesWithPairwiseComparison(t *testing.T) {
	alphabet := []rune("aAbBkKiIsS\u212a\u017f\u0130\u0131-_\u00dfx")
	var words []string
	var gen func(prefix string, n int)
	gen = func(prefix string, n int) {
		words = append(words, prefix)
		if n == 0 {
			return
		}
		for _, r := range alphabet {
			gen(prefix+string(r), n-1)
		}
	}
	gen("", 3)
	for _, name := range []string{"ik", "kind", "a_b", "s", "ab"} {
		schema := []*openapi3.Schema{objectSchema(name)}
		for _, key := range words {
			if key == name {
				continue
			}
			if pairwiseLooselyEqual(name, key) {
				require.Equal(t, name, looseMatch(schema, key), "%q vs %q", name, key)
			}
		}
	}
}

// pairwiseLooselyEqual is the comparison the index replaced: slow, and the
// reference for what must be caught.
func pairwiseLooselyEqual(a, b string) bool {
	strip := func(s string) string { return strings.NewReplacer("-", "", "_", "").Replace(s) }
	for _, f := range []func(string) string{func(s string) string { return s }, strip} {
		x, y := f(a), f(b)
		if strings.EqualFold(x, y) ||
			strings.Map(unicode.ToLower, x) == strings.Map(unicode.ToLower, y) ||
			strings.Map(unicode.ToUpper, x) == strings.Map(unicode.ToUpper, y) {
			return true
		}
	}
	return false
}

// The folded property names are built once per schema, not once per request
// or per key: the cost of a key must not grow with the properties.
func TestLooseIndexIsBuiltOncePerSchema(t *testing.T) {
	schema := objectSchema("name", "kind", "size")
	before := looseBuilds.Load()
	for i := range 200 {
		assert.Empty(t, looseMatch([]*openapi3.Schema{schema}, "unknown"+strconv.Itoa(i)))
	}
	assert.Equal(t, int64(1), looseBuilds.Load()-before)

}

// Through the pipeline: the first request indexes the contract's schemas, the
// next ones build nothing.
func TestLooseIndexSurvivesRequests(t *testing.T) {
	doc, err := openapi3.NewLoader().LoadFromData([]byte(spec))
	require.NoError(t, err)
	ok := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) })
	h, err := NewPipeline(doc, PipelineConfig{MaxBodyBytes: 1024}, func(m Mount) {
		m.Router.With(m.RouteMiddlewares...).Post("/things", ok)
	})
	require.NoError(t, err)
	send := func() {
		req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/things", strings.NewReader(`{"name":"a","x1":1,"x2":2,"parts":[{"y":1}],"labels":{"k":{"z":1}}}`))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		assert.Equal(t, http.StatusNoContent, rec.Code)
	}
	before := looseBuilds.Load()
	send()
	first := looseBuilds.Load() - before
	assert.Positive(t, first)
	for range 100 {
		send()
	}
	assert.Equal(t, first, looseBuilds.Load()-before, "no index may be rebuilt by later requests")
}

// Many keys the contract does not know must stay cheap: this is the body that
// once cost over a second.
func TestUnknownKeysAreCheap(t *testing.T) {
	var b strings.Builder
	b.WriteString(`{"name":"a"`)
	for i := 0; b.Len() < 1<<20; i++ {
		b.WriteString(`,"k` + strconv.Itoa(i) + `":0`)
	}
	b.WriteString("}")
	value, err := parseStrictJSON([]byte(b.String()))
	require.NoError(t, err)
	schema := objectSchema("name", "role", "parts", "labels", "kind", "size", "count", "note")
	start := time.Now()
	assert.Empty(t, inexactKey(value, []*openapi3.Schema{schema}, ""))
	assert.Less(t, time.Since(start), 500*time.Millisecond)
}

func BenchmarkUnknownKeys(b *testing.B) {
	var sb strings.Builder
	sb.WriteString(`{"name":"a"`)
	for i := 0; sb.Len() < 1<<20; i++ {
		sb.WriteString(`,"k` + strconv.Itoa(i) + `":0`)
	}
	sb.WriteString("}")
	data := []byte(sb.String())
	schema := objectSchema("name", "role", "parts", "labels", "kind", "size", "count", "note")
	b.SetBytes(int64(len(data)))
	b.ResetTimer()
	for range b.N {
		value, err := decodeStrictJSON(bytes.NewReader(data), nil, &openapi3.SchemaRef{Value: schema}, nil)
		if err != nil || value == nil {
			b.Fatal(err)
		}
	}
}

func TestTheRealContractsPipeline(t *testing.T) {
	h, err := NewHandler(stubAPI{}, PipelineConfig{MaxBodyBytes: 1024})
	require.NoError(t, err)

	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/v1/health", nil))
	assert.Equal(t, http.StatusOK, rec.Code)

	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/v1/health", nil))
	assert.Equal(t, http.StatusMethodNotAllowed, rec.Code)
	assert.JSONEq(t, `{"code":"method_not_allowed","message":"this method is not allowed on this path"}`, rec.Body.String())

	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/mcp/x", nil))
	assert.Equal(t, http.StatusNotFound, rec.Code)
	assert.JSONEq(t, `{"code":"not_found","message":"no such path"}`, rec.Body.String())
}
