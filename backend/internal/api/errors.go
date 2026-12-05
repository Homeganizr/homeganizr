package api

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"reflect"
	"strings"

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
		RequestErrorHandlerFunc:  RequestError,
		ResponseErrorHandlerFunc: ResponseError,
	}
}

// RequestError answers a request body the strict handler could not decode
// into the operation's request object.
func RequestError(w http.ResponseWriter, r *http.Request, err error) {
	ctx := r.Context()
	var tooLarge *http.MaxBytesError
	if errors.As(err, &tooLarge) {
		observability.Logger(ctx).WarnContext(ctx, "request body too large")
		writeJSONError(w, http.StatusRequestEntityTooLarge, "payload_too_large", "the request body is too large")
		return
	}
	message := "the request body could not be decoded"
	var typeErr *json.UnmarshalTypeError
	if errors.As(err, &typeErr) && typeErr.Field != "" {
		// Field is the JSON path of the property, from the contract's names.
		message = fmt.Sprintf("the request body field %q has the wrong type", "/"+strings.ReplaceAll(typeErr.Field, ".", "/"))
	}
	// The decoder's message can quote the input: it goes to the debug log only.
	observability.Logger(ctx).WarnContext(ctx, "request body could not be decoded", "reason", message)
	observability.Logger(ctx).DebugContext(ctx, "request body could not be decoded", "error", err)
	writeJSONError(w, http.StatusBadRequest, "invalid_request", message)
}

// ResponseError answers a handler that failed.
func ResponseError(w http.ResponseWriter, r *http.Request, err error) {
	observability.Logger(r.Context()).ErrorContext(r.Context(), "handler failed", "error", err)
	writeJSONError(w, http.StatusInternalServerError, "internal", "internal error")
}

// BindError answers a path or query parameter that the generated router
// could not bind (a malformed uuid or date, 5.0 for an integer). The
// generated default sends err.Error() as text/plain, with Go internals and the
// rejected value. This names the parameter, from the contract, and nothing else.
func BindError(w http.ResponseWriter, r *http.Request, err error) {
	ctx := r.Context()
	name, kind := paramName(err)
	message := "a request parameter could not be read"
	switch {
	case name != "" && kind == "RequiredParamError":
		message = fmt.Sprintf("parameter %q is required", name)
	case name != "":
		message = fmt.Sprintf("parameter %q could not be read", name)
	}
	observability.Logger(ctx).WarnContext(ctx, "request parameter could not be read", "reason", message)
	observability.Logger(ctx).DebugContext(ctx, "request parameter could not be read", "error", err)
	writeJSONError(w, http.StatusBadRequest, "invalid_request", message)
}

// paramName returns the ParamName field of the generated binding error types
// (each generated package declares its own) and the type's name, or "".
func paramName(err error) (string, string) {
	for e := err; e != nil; e = errors.Unwrap(e) {
		v := reflect.ValueOf(e)
		if v.Kind() == reflect.Pointer {
			v = v.Elem()
		}
		if v.Kind() != reflect.Struct {
			continue
		}
		if f := v.FieldByName("ParamName"); f.IsValid() && f.Kind() == reflect.String {
			return f.String(), v.Type().Name()
		}
	}
	return "", ""
}

// NotFound answers a path the contract does not have.
func NotFound(w http.ResponseWriter, _ *http.Request) {
	writeJSONError(w, http.StatusNotFound, "not_found", "no such path")
}

// MethodNotAllowed answers a method the contract does not have for a path.
func MethodNotAllowed(w http.ResponseWriter, _ *http.Request) {
	writeJSONError(w, http.StatusMethodNotAllowed, "method_not_allowed", "this method is not allowed on this path")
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
