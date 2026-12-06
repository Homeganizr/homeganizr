package api

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

type failingAPI struct{ gen.StrictServerInterface }

func (failingAPI) GetHealth(context.Context, gen.GetHealthRequestObject) (gen.GetHealthResponseObject, error) {
	return nil, errors.New(`pq: password authentication failed for user "homeganizr" at 10.0.0.5`)
}

func TestStrictHandlerErrorsAreLoggedAndGeneric(t *testing.T) {
	logger, logs := logtest.New(t)
	h := gen.NewStrictHandlerWithOptions(failingAPI{}, nil, StrictOptions())

	req := httptest.NewRequestWithContext(observability.WithLogger(t.Context(), logger), http.MethodGet, "/api/v1/health", nil)
	rec := httptest.NewRecorder()
	h.GetHealth(rec, req)

	assert.Equal(t, http.StatusInternalServerError, rec.Code)
	assert.JSONEq(t, `{"code":"internal","message":"internal error"}`, rec.Body.String())
	assert.NotContains(t, rec.Body.String(), "password")
	assert.NotContains(t, logs.Text(), "password", "a foreign error's text never reaches the log")
	assert.Contains(t, logs.Text(), `"error":"detail hidden"`)
}

func TestStrictRequestErrorIsGeneric(t *testing.T) {
	h := StrictOptions().RequestErrorHandlerFunc
	rec := httptest.NewRecorder()
	h(rec, httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", nil), errors.New("invalid character 'x' in /home/secret/path"))
	assert.Equal(t, http.StatusBadRequest, rec.Code)
	assert.JSONEq(t, `{"code":"invalid_request","message":"the request body could not be decoded"}`, rec.Body.String())

	rec = httptest.NewRecorder()
	h(rec, httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", nil), &http.MaxBytesError{Limit: 1})
	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
}

type stubAPI struct{ gen.StrictServerInterface } // only GetHealth is served

func (stubAPI) GetHealth(context.Context, gen.GetHealthRequestObject) (gen.GetHealthResponseObject, error) {
	return gen.GetHealth200JSONResponse{Status: gen.Ok, Version: "t"}, nil
}

// The generated router's default answers a parameter it cannot bind with
// text/plain and err.Error(): Go internals and the rejected value.
func TestBindErrorsUseTheErrorShape(t *testing.T) {
	cause := errors.New("error unmarshaling 'SECRET' text as *uuid.UUID: invalid UUID length: 6")
	for _, tc := range []struct {
		err  error
		want string
	}{
		{&gen.InvalidParamFormatError{ParamName: "taskId", Err: cause}, `parameter "taskId" could not be read`},
		{&gen.RequiredParamError{ParamName: "tag"}, `parameter "tag" is required`},
		{cause, "a request parameter could not be read"},
	} {
		rec := httptest.NewRecorder()
		BindError(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil), tc.err)
		assert.Equal(t, http.StatusBadRequest, rec.Code)
		assert.Equal(t, "application/json", rec.Header().Get("Content-Type"))
		assert.JSONEq(t, `{"code":"invalid_request","message":`+strconv.Quote(tc.want)+`}`, rec.Body.String())
	}
}

func TestDecodeErrorsNameTheFieldNotTheValue(t *testing.T) {
	var target struct {
		Room struct {
			Count int `json:"count"`
		} `json:"room"`
	}
	err := json.Unmarshal([]byte(`{"room":{"count":5.5}}`), &target)
	require.Error(t, err)
	rec := httptest.NewRecorder()
	RequestError(rec, httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", nil), err)
	assert.Equal(t, http.StatusBadRequest, rec.Code)
	assert.JSONEq(t, `{"code":"invalid_request","message":"the request body field \"/room/count\" has the wrong type"}`, rec.Body.String())
}

func TestValidatorServerErrorsAreGeneric(t *testing.T) {
	rec := httptest.NewRecorder()
	writeError(t.Context(), errors.New("dial tcp 10.0.0.5:5432: refused"), rec, http.StatusInternalServerError)
	assert.Equal(t, http.StatusInternalServerError, rec.Code)
	assert.JSONEq(t, `{"code":"internal","message":"internal error"}`, rec.Body.String())
}

func loadSpec(t *testing.T) *openapi3.T {
	t.Helper()
	doc, err := openapi3.NewLoader().LoadFromData([]byte(spec))
	require.NoError(t, err)
	return doc
}

// pipelineFor is the pipeline for the test contract with h as every operation.
func pipelineFor(t *testing.T, maxBody int64, h http.Handler) http.Handler {
	t.Helper()
	p, err := NewPipeline(loadSpec(t), PipelineConfig{MaxBodyBytes: maxBody}, func(m Mount) {
		m.Router.With(m.RouteMiddlewares...).Post("/things", h.ServeHTTP)
	})
	require.NoError(t, err)
	return p
}

func TestMaxBodyAnnouncedSize(t *testing.T) {
	reached := false
	h := MaxBody(10)(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { reached = true }))
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/things", strings.NewReader(strings.Repeat("x", 11)))
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
	assert.False(t, reached)
	assert.JSONEq(t, `{"code":"payload_too_large","message":"the request body is too large"}`, rec.Body.String())
}

func TestMaxBodyUnannouncedSizeIsCutOff(t *testing.T) {
	// A chunked body has no Content-Length: the limit is enforced while reading,
	// and the validator turns the read error into 413.
	h := pipelineFor(t, 32, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		t.Fatal("must not reach the handler")
	}))
	body := `{"name":"` + strings.Repeat("x", 100) + `"}`
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/things", io.NopCloser(strings.NewReader(body)))
	req.ContentLength = -1
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code, rec.Body.String())
	assert.JSONEq(t, `{"code":"payload_too_large","message":"the request body is too large"}`, rec.Body.String())
}

func TestMaxBodyAllowsSmallBodies(t *testing.T) {
	h := pipelineFor(t, 1024, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	}))
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/things", strings.NewReader(`{"name":"a"}`))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusNoContent, rec.Code)
}
