package api

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// writeJSONError answers with the standard Error schema.
func writeJSONError(w http.ResponseWriter, status int, code, message string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(gen.Error{Code: code, Message: message})
}

// StrictOptions are the error handlers of the generated strict server. The
// generated defaults send err.Error() to the client, which would hand a
// database or internal error to anyone who triggers one. These log the error
// and answer with the standard Error schema and a fixed, generic message.
func StrictOptions() gen.StrictHTTPServerOptions {
	return gen.StrictHTTPServerOptions{
		RequestErrorHandlerFunc: func(w http.ResponseWriter, r *http.Request, err error) {
			observability.Logger(r.Context()).WarnContext(r.Context(), "request could not be decoded", "error", err)
			var tooLarge *http.MaxBytesError
			if errors.As(err, &tooLarge) {
				writeJSONError(w, http.StatusRequestEntityTooLarge, "payload_too_large", "the request body is too large")
				return
			}
			writeJSONError(w, http.StatusBadRequest, "invalid_request", "the request could not be understood")
		},
		ResponseErrorHandlerFunc: func(w http.ResponseWriter, r *http.Request, err error) {
			observability.Logger(r.Context()).ErrorContext(r.Context(), "handler failed", "error", err)
			writeJSONError(w, http.StatusInternalServerError, "internal", "internal error")
		},
	}
}

// MaxBody limits request bodies to n bytes. A request that announces more is
// refused with 413 before any handler runs; one that does not announce its
// size is cut off when it reads past the limit (readers see *http.MaxBytesError).
func MaxBody(n int64) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.ContentLength > n {
				writeJSONError(w, http.StatusRequestEntityTooLarge, "payload_too_large", "the request body is too large")
				return
			}
			r.Body = http.MaxBytesReader(w, r.Body, n)
			next.ServeHTTP(w, r)
		})
	}
}
