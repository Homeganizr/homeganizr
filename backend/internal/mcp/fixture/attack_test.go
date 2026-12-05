package fixture_test

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// deepRooms nests n rooms through "parent".
func deepRooms(n int) string {
	return strings.Repeat(`{"parent":`, n) + `{}` + strings.Repeat(`}`, n)
}

// bodyAttacks are request bodies that must never reach the handler. Each is a
// way for what the contract validator reads to differ from what Go's JSON
// decoding hands the handler, or a body the pipeline cannot read for certain.
// Values marked SECRET would break a rule of the contract if they got through
// (Thing.name maxLength 10, Thing.kind enum, Room.size maximum 3).
var bodyAttacks = []struct{ name, body string }{
	// The two triggers of the review, at the top level and nested.
	{"wrong case with an out-of-range number", `{"name":"ok","NAME":"SECRET-WAY-TOO-LONG","x":1e400}`},
	{"nested wrong case with an out-of-range number", `{"name":"ok","room":{"size":1,"SIZE":99,"x":1e400}}`},
	{"wrong case with trailing data", `{"name":"ok","NAME":"SECRET-WAY-TOO-LONG"} 1`},
	{"nested wrong case with trailing data", `{"name":"ok","room":{"size":1,"SIZE":99}} 1`},

	// Wrong case on its own, and the case folding encoding/json applies.
	{"wrong case", `{"name":"ok","Kind":"SECRET"}`},
	{"wrong case before the exact key", `{"NAME":"SECRET-WAY-TOO-LONG","name":"ok"}`},
	{"nested wrong case before the exact key", `{"name":"ok","room":{"SIZE":99,"size":1}}`},
	{"wrong case written with escapes", `{"name":"ok","NAME":"SECRET-WAY-TOO-LONG"}`},
	{"Kelvin sign for k", "{\"name\":\"ok\",\"kind\":\"lamp\",\"\u212aind\":\"SECRET\"}"},
	{"Kelvin sign for k, escaped", `{"name":"ok","kind":"lamp","\u212aind":"SECRET"}`},
	{"nested long s for s", "{\"name\":\"ok\",\"room\":{\"size\":1,\"\u017fize\":99}}"},
	{"delimiter variant (case-insensitive matching of encoding/json v2)", `{"name":"ok","ki_nd":"SECRET"}`},

	// Duplicate keys: encoding/json keeps the last one.
	{"duplicate key", `{"name":"SECRET-WAY-TOO-LONG","name":"ok"}`},
	{"nested duplicate key", `{"name":"ok","room":{"size":99,"size":1}}`},

	// Numbers a float64 cannot hold.
	{"out-of-range number", `{"name":"ok","x":1e400}`},
	{"nested out-of-range number", `{"name":"ok","room":{"x":-1e400}}`},
	{"out-of-range number in a contract field", `{"name":"ok","count":1e400}`},

	// Anything after the value.
	{"trailing value", `{"name":"ok"} 1`},
	{"second object", `{"name":"ok"}{"name":"SECRET-WAY-TOO-LONG"}`},
	{"trailing garbage", `{"name":"ok"}]`},
	{"nested trailing value", `{"name":"ok","room":{"size":1}} {"room":{"size":99}}`},

	// Bytes that are not plain JSON text.
	{"invalid UTF-8 in a value", "{\"name\":\"o\xffk\"}"},
	{"invalid UTF-8 in a key", "{\"name\":\"ok\",\"room\":{\"si\xc3\":99}}"},
	{"byte order mark", "\xef\xbb\xbf{\"name\":\"ok\"}"},
	{"white space only", "   "},
	{"not an object", `[{"name":"ok"}]`},

	// Nulls where the contract allows none.
	{"null body", `null`},
	{"null required field", `{"name":null}`},
	{"nested null object", `{"name":"ok","room":null}`},

	// Nesting deeper than any contract needs.
	{"deeply nested object", `{"name":"ok","room":` + deepRooms(100) + `}`},
	{"deeply nested array", strings.Repeat("[", 2000) + strings.Repeat("]", 2000)},
}

func TestBodyAttacksNeverReachTheHandler(t *testing.T) {
	for _, tc := range bodyAttacks {
		t.Run(tc.name, func(t *testing.T) {
			e := start(t)

			rec := e.http(t, http.MethodPost, "/things", tc.body)
			assert.Equal(t, http.StatusBadRequest, rec.Code, rec.Body.String())
			assert.Equal(t, "application/json", rec.Header().Get("Content-Type"))
			assert.NotContains(t, rec.Body.String(), "SECRET")
			assert.Zero(t, e.fake.calls(), "over HTTP, the handler was reached")

			status, answer := e.rawToolCall(t, "create_thing", `{"body":`+tc.body+`}`)
			assert.False(t, succeeded(status, answer), "over MCP, the call succeeded: %s", answer)
			assert.NotContains(t, answer, "SECRET")
			assert.Zero(t, e.fake.calls(), "over MCP, the handler was reached")
		})
	}
}

// The harness itself: a body that respects the contract gets through both ways.
func TestAValidBodyPassesTheAttackHarness(t *testing.T) {
	e := start(t)
	body := `{"name":"ok","kind":"lamp","count":2,"note":null,"room":{"name":"a","size":3,"parent":{"name":"b"}}}`
	rec := e.http(t, http.MethodPost, "/things", body)
	assert.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	status, answer := e.rawToolCall(t, "create_thing", `{"body":`+body+`}`)
	assert.True(t, succeeded(status, answer), answer)
	assert.Equal(t, 2, e.fake.calls())
}

// rawToolCall posts one tools/call to the MCP endpoint with the arguments
// exactly as given, bytes the SDK client could not send, and returns the
// HTTP status and the answer.
func (e env) rawToolCall(t *testing.T, tool, args string) (int, string) {
	t.Helper()
	envelope := `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"` + tool + `","arguments":` + args + `}}`
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, e.url, strings.NewReader(envelope))
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json, text/event-stream")
	res, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	return res.StatusCode, string(b)
}

// succeeded reports whether a raw tools/call answer is a successful result.
func succeeded(status int, answer string) bool {
	if status != http.StatusOK {
		return false
	}
	var msg struct {
		Result *struct {
			IsError bool `json:"isError"`
		} `json:"result"`
	}
	if json.Unmarshal([]byte(answer), &msg) != nil || msg.Result == nil {
		return false
	}
	return !msg.Result.IsError
}
