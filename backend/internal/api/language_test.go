package api

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// languages are the Accept-Language headers tried, with the language each
// answer must be in.
var languages = []struct {
	header string
	lang   language.Tag
}{
	{"en", i18n.English},
	{"fr-FR,fr;q=0.9", i18n.French},
	{"es", i18n.Spanish},
	{"de", i18n.English},
}

// Every error the pipeline answers keeps its status and code, and carries its
// message in the language of the request's Accept-Language header.
func TestErrorsFollowTheRequestLanguage(t *testing.T) {
	// The test is only meaningful if the catalogues differ for some of these.
	require.NotEqual(t, i18n.Render(i18n.English, i18n.ErrorPayloadTooLargeBody, nil), i18n.Render(i18n.French, i18n.ErrorPayloadTooLargeBody, nil))
	require.NotEqual(t, i18n.Render(i18n.English, i18n.ErrorPayloadTooLargeBody, nil), i18n.Render(i18n.Spanish, i18n.ErrorPayloadTooLargeBody, nil))

	tests := []struct {
		name         string
		method, path string
		contentType  string
		body         string
		status       int
		code         string
		id           i18n.MessageID
		data         i18n.Data
	}{
		{"body too large", http.MethodPost, "/things", "application/json", `{"name":"` + strings.Repeat("x", 2000) + `"}`, 413, "payload_too_large", i18n.ErrorPayloadTooLargeBody, nil},
		{"body that is not JSON", http.MethodPost, "/things", "application/json", `{nope`, 400, "invalid_request", i18n.ErrorInvalidRequestBodyNotJSON, nil},
		{"loosely spelled field", http.MethodPost, "/things", "application/json", `{"NAME":"a"}`, 400, "invalid_request", i18n.ErrorInvalidRequestBodyFieldSpelling, i18n.Data{"Field": "/name"}},
		{"field breaking a rule", http.MethodPost, "/things", "application/json", `{"name":"toolong"}`, 400, "invalid_request", i18n.ErrorContractBodyFieldUnsatisfied, i18n.Data{"Field": "/name", "Keyword": "maxLength"}},
		{"missing body", http.MethodPost, "/things", "application/json", ``, 400, "invalid_request", i18n.ErrorContractBodyRequired, nil},
		{"missing query parameter", http.MethodGet, "/things", "", ``, 400, "invalid_request", i18n.ErrorContractQueryParameterRequired, i18n.Data{"Name": "limit"}},
		{"query parameter breaking a rule", http.MethodGet, "/things?limit=0", "", ``, 400, "invalid_request", i18n.ErrorContractQueryParameterUnsatisfied, i18n.Data{"Name": "limit", "Keyword": "minimum"}},
		{"body that is not JSON by type", http.MethodPost, "/things", "text/plain", `x`, 415, "unsupported_media_type", i18n.ErrorUnsupportedMediaTypeNoJSON, nil},
		{"unknown path", http.MethodGet, "/nothing", "", ``, 404, "not_found", i18n.ErrorNotFoundPath, nil},
		{"method not in the contract", http.MethodDelete, "/things", "", ``, 405, "method_not_allowed", i18n.ErrorMethodNotAllowedPath, nil},
	}
	doc := loadSpec(t)
	ok := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) })
	p, err := NewPipeline(doc, PipelineConfig{MaxBodyBytes: 1024}, func(m Mount) {
		m.Router.With(m.RouteMiddlewares...).Get("/things", ok)
		m.Router.With(m.RouteMiddlewares...).Post("/things", ok)
	})
	require.NoError(t, err)
	h := i18n.Middleware(p)

	for _, tt := range tests {
		for _, l := range languages {
			t.Run(tt.name+"/"+l.header, func(t *testing.T) {
				req := httptest.NewRequestWithContext(t.Context(), tt.method, tt.path, strings.NewReader(tt.body))
				if tt.contentType != "" && tt.body != "" {
					req.Header.Set("Content-Type", tt.contentType)
				}
				req.Header.Set("Accept-Language", l.header)
				rec := httptest.NewRecorder()
				h.ServeHTTP(rec, req)
				assert.Equal(t, tt.status, rec.Code)
				var e gen.Error
				require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e), rec.Body.String())
				assert.Equal(t, tt.code, e.Code)
				assert.Equal(t, i18n.Render(l.lang, tt.id, tt.data), e.Message)
			})
		}
	}
}

// The error answers written outside the validator (the strict handler's
// decoding and failure handlers, the generated router's binding errors)
// follow the language too.
func TestDirectErrorAnswersFollowTheLanguage(t *testing.T) {
	var target struct {
		Count int `json:"count"`
	}
	typeErr := json.Unmarshal([]byte(`{"count":"x"}`), &target)
	require.Error(t, typeErr)
	tests := []struct {
		name   string
		answer func(w http.ResponseWriter, r *http.Request)
		status int
		code   string
		id     i18n.MessageID
		data   i18n.Data
	}{
		{"undecodable body", func(w http.ResponseWriter, r *http.Request) { RequestError(w, r, errors.New("x")) }, 400, "invalid_request", i18n.ErrorInvalidRequestBodyUndecodable, nil},
		{"field of the wrong type", func(w http.ResponseWriter, r *http.Request) { RequestError(w, r, typeErr) }, 400, "invalid_request", i18n.ErrorInvalidRequestBodyFieldWrongType, i18n.Data{"Field": "/count"}},
		{"body too large", func(w http.ResponseWriter, r *http.Request) { RequestError(w, r, &http.MaxBytesError{Limit: 1}) }, 413, "payload_too_large", i18n.ErrorPayloadTooLargeBody, nil},
		{"handler failed", func(w http.ResponseWriter, r *http.Request) { ResponseError(w, r, errors.New("db down")) }, 500, "internal", i18n.ErrorInternalUnexpected, nil},
		{"unreadable parameter", func(w http.ResponseWriter, r *http.Request) {
			BindError(w, r, &gen.InvalidParamFormatError{ParamName: "taskId", Err: errors.New("x")})
		}, 400, "invalid_request", i18n.ErrorInvalidRequestNamedParameterUnread, i18n.Data{"Name": "taskId"}},
		{"missing parameter", func(w http.ResponseWriter, r *http.Request) {
			BindError(w, r, &gen.RequiredParamError{ParamName: "tag"})
		}, 400, "invalid_request", i18n.ErrorInvalidRequestNamedParameterRequired, i18n.Data{"Name": "tag"}},
		{"unnamed parameter", func(w http.ResponseWriter, r *http.Request) { BindError(w, r, errors.New("x")) }, 400, "invalid_request", i18n.ErrorInvalidRequestParameterUnreadable, nil},
		{"validator failure", func(w http.ResponseWriter, r *http.Request) {
			writeError(r.Context(), errors.New("x"), w, http.StatusInternalServerError)
		}, 500, "internal", i18n.ErrorInternalUnexpected, nil},
		{"authentication", func(w http.ResponseWriter, r *http.Request) {
			writeError(r.Context(), errors.New("x"), w, http.StatusUnauthorized)
		}, 401, "unauthorized", i18n.ErrorUnauthorizedRequired, nil},
	}
	for _, tt := range tests {
		for _, l := range languages {
			t.Run(tt.name+"/"+l.header, func(t *testing.T) {
				req := httptest.NewRequestWithContext(i18n.WithLanguage(t.Context(), i18n.Match(l.header)), http.MethodPost, "/", nil)
				rec := httptest.NewRecorder()
				tt.answer(rec, req)
				assert.Equal(t, tt.status, rec.Code)
				var e gen.Error
				require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e), rec.Body.String())
				assert.Equal(t, tt.code, e.Code)
				assert.Equal(t, i18n.Render(l.lang, tt.id, tt.data), e.Message)
			})
		}
	}
}

// What is logged as the reason stays English whatever the request's
// language: only the answer is translated.
func TestRefusalReasonsAreLoggedInEnglish(t *testing.T) {
	english := i18n.Render(i18n.English, i18n.ErrorContractBodyFieldUnsatisfied, i18n.Data{"Field": "/name", "Keyword": "maxLength"})
	french := i18n.Render(i18n.French, i18n.ErrorContractBodyFieldUnsatisfied, i18n.Data{"Field": "/name", "Keyword": "maxLength"})
	require.NotEqual(t, english, french)

	ctx, logs := logtest.Context(t, i18n.WithLanguage(t.Context(), i18n.French))
	p := pipelineFor(t, 1024, http.HandlerFunc(func(http.ResponseWriter, *http.Request) { t.Fatal("must not reach the handler") }))
	req := httptest.NewRequestWithContext(ctx, http.MethodPost, "/things", strings.NewReader(`{"name":"toolong"}`))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	p.ServeHTTP(rec, req)
	require.Equal(t, http.StatusBadRequest, rec.Code)
	assert.Contains(t, rec.Body.String(), mustJSON(t, french))

	assert.Equal(t, english, logs.One("request refused").Str(observability.KeyReason))
	assert.NotContains(t, logs.Text(), mustJSON(t, french))
}

func mustJSON(t *testing.T, s string) string {
	t.Helper()
	b, err := json.Marshal(s)
	require.NoError(t, err)
	return strings.Trim(string(b), `"`)
}
