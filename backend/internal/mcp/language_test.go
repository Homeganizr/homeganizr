package mcp

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
)

var languages = []struct {
	header string
	lang   language.Tag
}{
	{"en", i18n.English},
	{"fr", i18n.French},
	{"es-MX", i18n.Spanish},
	{"de", i18n.English},
}

// languageServer serves MCP behind the language middleware, as the public
// router does.
func languageServer(t *testing.T, impl gen.StrictServerInterface, policy ToolPolicy) string {
	t.Helper()
	return languageServerWith(t, impl, policy, api.PipelineConfig{})
}

// languageServerWith is languageServer with cfg's authentication.
func languageServerWith(t *testing.T, impl gen.StrictServerInterface, policy ToolPolicy, cfg api.PipelineConfig) string {
	t.Helper()
	cfg.MaxBodyBytes = 1 << 20
	h, err := api.NewHandler(impl, cfg)
	require.NoError(t, err)
	srv, err := New(Config{API: h, Policy: policy, Logger: logtest.Discard()})
	require.NoError(t, err)
	ts := httptest.NewServer(i18n.Middleware(srv.Handler()))
	t.Cleanup(ts.Close)
	return ts.URL
}

func postIn(t *testing.T, url, acceptLanguage, method, body string) (int, string) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), method, url, strings.NewReader(body))
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json, text/event-stream")
	req.Header.Set("Accept-Language", acceptLanguage)
	res, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	return res.StatusCode, string(b)
}

// toolErrorIn calls a tool and returns the Error its failed result holds.
func toolErrorIn(t *testing.T, url, acceptLanguage, params string) gen.Error {
	t.Helper()
	status, answer := postIn(t, url, acceptLanguage, http.MethodPost, `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":`+params+`}`)
	require.Equal(t, http.StatusOK, status, answer)
	var msg struct {
		Result struct {
			IsError bool `json:"isError"`
			Content []struct {
				Text string `json:"text"`
			} `json:"content"`
		} `json:"result"`
	}
	require.NoError(t, json.Unmarshal([]byte(answer), &msg), answer)
	require.True(t, msg.Result.IsError, answer)
	require.Len(t, msg.Result.Content, 1, answer)
	var e gen.Error
	require.NoError(t, json.Unmarshal([]byte(msg.Result.Content[0].Text), &e), answer)
	return e
}

// Tool results carry their message in the language of the /mcp request's
// Accept-Language header, with the same code in every language.
func TestToolResultsFollowTheRequestLanguage(t *testing.T) {
	require.NotEqual(t, i18n.Render(i18n.English, i18n.ErrorToolDisabled, nil), i18n.Render(i18n.French, i18n.ErrorToolDisabled, nil),
		"the test is only meaningful if the catalogues differ")

	ok := languageServer(t, handler.New(stubHealth{}, nil, nil, nil), nil)
	down := languageServer(t, handler.New(stubHealth{err: errors.New("db down")}, nil, nil, nil), nil)
	disabled := languageServer(t, handler.New(stubHealth{}, nil, nil, nil), denyTool("get_health"))
	panics := languageServer(t, panicking{}, nil)
	signedIn := languageServerWith(t, handler.New(stubHealth{}, nil, nil, nil), nil,
		api.PipelineConfig{Authenticator: oneMember{}, Carriers: []api.Carrier{everyRequest{}}})

	tests := []struct {
		name   string
		url    string
		params string
		code   string
		id     i18n.MessageID
		data   i18n.Data
	}{
		{"disabled tool", disabled, `{"name":"get_health"}`, "tool_disabled", i18n.ErrorToolDisabled, nil},
		{"unknown argument", ok, `{"name":"get_health","arguments":{"x":1}}`, "invalid_arguments", i18n.ErrorInvalidArgumentsUnknownName, nil},
		{"arguments not an object", ok, `{"name":"preview_schedule","arguments":[]}`, "invalid_arguments", i18n.ErrorInvalidArgumentsNotObject, nil},
		{"not signed in", ok, `{"name":"get_me","arguments":{}}`, "not_signed_in", i18n.ErrorNotSignedIn, nil},
		{"refused by the pipeline", signedIn, `{"name":"preview_schedule","arguments":{"body":{"kind":"oneOff","when":{"mode":"noDate"},"Kind":"x"}}}`, "invalid_arguments", i18n.ErrorInvalidRequestBodyFieldSpelling, i18n.Data{"Field": "/kind"}},
		{"operation failed", down, `{"name":"get_health"}`, "unavailable", i18n.ErrorUnavailableDependency, nil},
		{"panic", panics, `{"name":"get_health"}`, "internal", i18n.ErrorInternalUnexpected, nil},
	}
	for _, tt := range tests {
		for _, l := range languages {
			t.Run(tt.name+"/"+l.header, func(t *testing.T) {
				e := toolErrorIn(t, tt.url, l.header, tt.params)
				assert.Equal(t, tt.code, e.Code)
				assert.Equal(t, i18n.Render(l.lang, tt.id, tt.data), e.Message)
			})
		}
	}
}

// A result with no JSON body gets a text in the call's language.
func TestResultsWithoutABodyFollowTheLanguage(t *testing.T) {
	for _, l := range languages {
		ctx := i18n.WithLanguage(t.Context(), l.lang)
		assert.Equal(t, i18n.Render(l.lang, i18n.MCPResultNoContent, nil), text(t, jsonResult(ctx, nil, false)))
		assert.Equal(t, i18n.Render(l.lang, i18n.MCPResultFailed, nil), text(t, jsonResult(ctx, []byte("not json"), true)))
	}
}

// The transport's own refusals are in the standard Error shape and in the
// request's language; JSON-RPC protocol messages stay English.
func TestTransportRefusalsFollowTheRequestLanguage(t *testing.T) {
	url := languageServer(t, handler.New(stubHealth{}, nil, nil, nil), nil)
	panicky := languageServer(t, handler.New(stubHealth{}, nil, nil, nil), panickingPolicy{})
	for _, l := range languages {
		t.Run(l.header, func(t *testing.T) {
			check := func(status int, answer string, wantStatus int, code string, id i18n.MessageID) {
				t.Helper()
				assert.Equal(t, wantStatus, status, answer)
				var e gen.Error
				require.NoError(t, json.Unmarshal([]byte(answer), &e), answer)
				assert.Equal(t, code, e.Code)
				assert.Equal(t, i18n.Render(l.lang, id, nil), e.Message)
			}
			status, answer := postIn(t, url, l.header, http.MethodPost, "["+healthCall+"]")
			check(status, answer, http.StatusBadRequest, "invalid_request", i18n.ErrorInvalidRequestBatch)
			status, answer = postIn(t, url, l.header, http.MethodPost, `{"jsonrpc":"2.0","id":1,"method":"unfinished`)
			assert.Equal(t, http.StatusBadRequest, status)
			assert.JSONEq(t, `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}`, answer)
			status, answer = postIn(t, url, l.header, http.MethodPost, `{"jsonrpc":"2.0","id":1,"method":"example/unknown"}`)
			assert.Equal(t, http.StatusBadRequest, status)
			assert.JSONEq(t, `{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"method not found"}}`, answer)
			status, answer = postIn(t, url, l.header, http.MethodDelete, "")
			check(status, answer, http.StatusMethodNotAllowed, "method_not_allowed", i18n.ErrorMethodNotAllowedPath)

			// A panic outside a tool call: the JSON-RPC message stays the
			// protocol's English, the Error in its data follows the language.
			_, answer = postIn(t, panicky, l.header, http.MethodPost, `{"jsonrpc":"2.0","id":1,"method":"tools/list"}`)
			var msg struct {
				Error struct {
					Message string    `json:"message"`
					Data    gen.Error `json:"data"`
				} `json:"error"`
			}
			require.NoError(t, json.Unmarshal([]byte(answer), &msg), answer)
			assert.Equal(t, "internal error", msg.Error.Message)
			assert.Equal(t, gen.Error{Code: "internal", Message: i18n.Render(l.lang, i18n.ErrorInternalUnexpected, nil)}, msg.Error.Data)
		})
	}
}
