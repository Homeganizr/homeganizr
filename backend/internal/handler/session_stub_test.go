package handler_test

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// The session operations are stubs for now. They must pass the contract
// pipeline (the cookie security scheme must not make the validator refuse a
// request) and then answer with the standard error.
func TestSessionStubsAnswerWithTheStandardError(t *testing.T) {
	h, err := api.NewHandler(handler.New(service.NewHealthService(fakeRepo{}, "v"), nil), api.PipelineConfig{MaxBodyBytes: 1 << 20})
	require.NoError(t, err)
	for _, tc := range []struct{ method, path, body string }{
		{http.MethodPost, "/api/v1/households", `{"name":"Sam","email":"sam@example.com","password":"correct horse","time_zone":"Europe/Paris"}`},
		{http.MethodGet, "/api/v1/household-creation", ""},
		{http.MethodPost, "/api/v1/session", `{"email":"sam@example.com","password":"x"}`},
		{http.MethodDelete, "/api/v1/session", ""},
		{http.MethodGet, "/api/v1/me", ""},
		{http.MethodPatch, "/api/v1/me", `{"language":"fr"}`},
	} {
		t.Run(tc.method+" "+tc.path, func(t *testing.T) {
			req := httptest.NewRequestWithContext(t.Context(), tc.method, tc.path, strings.NewReader(tc.body))
			if tc.body != "" {
				req.Header.Set("Content-Type", "application/json")
			}
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)
			assert.Equal(t, http.StatusInternalServerError, rec.Code)
			assert.Contains(t, rec.Body.String(), `"code":"internal"`)
		})
	}
}

// The contract's limits on the new bodies are enforced by the pipeline before
// any handler runs.
func TestSessionContractLimits(t *testing.T) {
	h, err := api.NewHandler(handler.New(service.NewHealthService(fakeRepo{}, "v"), nil), api.PipelineConfig{MaxBodyBytes: 1 << 20})
	require.NoError(t, err)
	for name, tc := range map[string]struct{ path, body string }{
		"password too short at creation": {"/api/v1/households", `{"name":"Sam","email":"a@b.c","password":"short","time_zone":"Europe/Paris"}`},
		"empty name":                     {"/api/v1/households", `{"name":"","email":"a@b.c","password":"correct horse","time_zone":"Europe/Paris"}`},
		"empty password at sign-in":      {"/api/v1/session", `{"email":"a@b.c","password":""}`},
	} {
		t.Run(name, func(t *testing.T) {
			req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, tc.path, strings.NewReader(tc.body))
			req.Header.Set("Content-Type", "application/json")
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)
			assert.Equal(t, http.StatusBadRequest, rec.Code)
		})
	}
}
