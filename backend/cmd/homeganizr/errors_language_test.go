package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// Through the whole public router, an error keeps its status and code and
// carries its message in the language of the Accept-Language header.
func TestErrorsAnswerInTheRequestLanguage(t *testing.T) {
	t.Parallel()
	s := newStack(t, testHTTPConfig())
	tests := []struct {
		name         string
		method, path string
		body         string
		status       int
		code         string
		id           i18n.MessageID
		data         i18n.Data
	}{
		{"malformed JSON", http.MethodPost, "/api/v1/session", `{"email":`, 400, "invalid_request", i18n.ErrorInvalidRequestBodyNotJSON, nil},
		{"body too large", http.MethodPost, "/api/v1/session", `{"email":"` + strings.Repeat("x", 2000) + `"}`, 413, "payload_too_large", i18n.ErrorPayloadTooLargeBody, nil},
		{"not signed in", http.MethodPost, "/api/v1/schedule/preview", `{"kind":"oneOff","when":{"mode":"noDate"}}`, 401, "not_signed_in", i18n.ErrorNotSignedIn, nil},
		{"unknown path", http.MethodGet, "/api/v1/nothing", "", 404, "not_found", i18n.ErrorNotFoundPath, nil},
		{"method not allowed", http.MethodGet, "/api/v1/schedule/preview", "", 405, "method_not_allowed", i18n.ErrorMethodNotAllowedPath, nil},
	}
	for _, tt := range tests {
		for header, lang := range map[string]language.Tag{"en": i18n.English, "fr": i18n.French, "es": i18n.Spanish, "de": i18n.English} {
			t.Run(tt.name+"/"+header, func(t *testing.T) {
				req := httptest.NewRequestWithContext(t.Context(), tt.method, tt.path, strings.NewReader(tt.body))
				if tt.body != "" {
					req.Header.Set("Content-Type", "application/json")
				}
				req.Header.Set("Accept-Language", header)
				rec := httptest.NewRecorder()
				s.public.ServeHTTP(rec, req)
				assert.Equal(t, tt.status, rec.Code)
				var e gen.Error
				require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e), rec.Body.String())
				assert.Equal(t, tt.code, e.Code)
				assert.Equal(t, i18n.Render(lang, tt.id, tt.data), e.Message)
			})
		}
	}
	assert.NotEqual(t, i18n.Render(i18n.English, i18n.ErrorInvalidRequestBodyNotJSON, nil), i18n.Render(i18n.Spanish, i18n.ErrorInvalidRequestBodyNotJSON, nil),
		"the test is only meaningful if the catalogues differ")
}
