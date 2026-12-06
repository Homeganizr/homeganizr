package mcp

import (
	"encoding/json"
	"io"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var things = Tool{
	Name:        "update_thing",
	Method:      http.MethodPut,
	Path:        "/things/{thingId}",
	PathParams:  []string{"thingId"},
	QueryParams: []string{"dryRun", "tag", "limit"},
	Body:        true,
}

func TestRequestIsTheOperationsHTTPRequest(t *testing.T) {
	req, err := things.request(t.Context(), json.RawMessage(`{"thingId":"a/b c","dryRun":true,"tag":["x","y"],"limit":5.0,"body":{"name":"lamp","NAME":1}}`))
	require.NoError(t, err)
	assert.Equal(t, http.MethodPut, req.Method)
	assert.Equal(t, "/things/a%2Fb%20c", req.URL.EscapedPath())
	assert.Equal(t, []string{"true"}, req.URL.Query()["dryRun"])
	assert.Equal(t, []string{"x", "y"}, req.URL.Query()["tag"])
	assert.Equal(t, []string{"5.0"}, req.URL.Query()["limit"], "numbers keep their exact text")
	assert.Equal(t, "application/json", req.Header.Get("Content-Type"))
	body, err := io.ReadAll(req.Body)
	require.NoError(t, err)
	assert.Equal(t, `{"name":"lamp","NAME":1}`, string(body), "the body is passed on byte for byte")
}

func TestRequestWithoutOptionalArguments(t *testing.T) {
	req, err := things.request(t.Context(), json.RawMessage(`{"thingId":"t1","dryRun":null}`))
	require.NoError(t, err)
	assert.Equal(t, "/things/t1", req.URL.RequestURI())
	assert.Equal(t, http.NoBody, req.Body)
	assert.Empty(t, req.Header.Get("Content-Type"))
}

func TestArgumentsThatCannotBecomeARequest(t *testing.T) {
	for _, args := range []string{
		`[]`, `"x"`, `null`,
		`{}`,                              // missing path parameter
		`{"thingId":"t","other":1}`,       // unknown name
		`{"thingid":"t"}`,                 // names are exact
		`{"thingId":{"a":1}}`,             // not a scalar
		`{"thingId":""}`,                  // an empty segment makes another path
		`{"thingId":"t","tag":[{"a":1}]}`, // not a list of scalars
	} {
		_, err := things.request(t.Context(), json.RawMessage(args))
		var argErr *argumentError
		assert.ErrorAs(t, err, &argErr, args)
	}
}

func TestStructuredContentOnlyForObjects(t *testing.T) {
	assert.NotNil(t, jsonResult(t.Context(), []byte(`{"a":1}`), false).StructuredContent)
	assert.Nil(t, jsonResult(t.Context(), []byte(`[{"a":1}]`), false).StructuredContent)
	assert.Nil(t, jsonResult(t.Context(), []byte(`3`), false).StructuredContent)
	assert.Nil(t, jsonResult(t.Context(), []byte(`"x"`), false).StructuredContent)
}
