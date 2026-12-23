package api

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"reflect"
	"strings"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// writeJSONError answers with the standard Error schema.
func writeJSONError(w http.ResponseWriter, status int, code, message string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	// Encoding a struct of two strings cannot fail; a write error means the
	// client is gone, and the refusal or failure is already logged.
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
		reason := i18n.Render(i18n.English, i18n.ErrorPayloadTooLargeBody, nil)
		observability.Refused(ctx, http.StatusRequestEntityTooLarge, observability.RuleBodyTooLarge, "", reason)
		writeJSONError(w, http.StatusRequestEntityTooLarge, "payload_too_large", i18n.RenderContext(ctx, i18n.ErrorPayloadTooLargeBody, nil))
		return
	}
	rule, field, id, data := "body_decode", "", i18n.ErrorInvalidRequestBodyUndecodable, i18n.Data(nil)
	var typeErr *json.UnmarshalTypeError
	if errors.As(err, &typeErr) && typeErr.Field != "" {
		// Field is the JSON path of the property, from the contract's names.
		field = "/" + strings.ReplaceAll(typeErr.Field, ".", "/")
		rule, id, data = "type", i18n.ErrorInvalidRequestBodyFieldWrongType, i18n.Data{"Field": field}
	}
	// The decoder's own message can quote the input: it is never logged.
	observability.Refused(ctx, http.StatusBadRequest, rule, field, i18n.Render(i18n.English, id, data))
	writeJSONError(w, http.StatusBadRequest, "invalid_request", i18n.RenderContext(ctx, id, data))
}

// ResponseError answers a handler that failed. A handler that failed
// because the request ran out of time (waiting for a password hashing slot,
// a database call cut off) gets the standard timeout answer, 504 timeout, and
// the Warn of the request deadline (observability.Timeout), not a 500. One
// that failed because the client went away is not a failure either
// (writeClientGone).
func ResponseError(w http.ResponseWriter, r *http.Request, err error) {
	ctx := r.Context()
	if deadlinePassed(ctx) {
		writeTimeout(ctx, w, err)
		return
	}
	if clientGone(ctx) {
		writeClientGone(ctx, w, err)
		return
	}
	if errors.Is(err, auth.ErrNotSignedIn) {
		// The member was signed in when the request arrived and removed
		// before it was done: the answer a request after the removal gets.
		observability.Refused(ctx, http.StatusUnauthorized, codeNotSignedIn, "", i18n.Render(i18n.English, i18n.ErrorNotSignedIn, nil))
		writeJSONError(w, http.StatusUnauthorized, codeNotSignedIn, i18n.RenderContext(ctx, i18n.ErrorNotSignedIn, nil))
		return
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "handler failed", observability.Err(err))
	writeJSONError(w, http.StatusInternalServerError, "internal", i18n.RenderContext(ctx, i18n.ErrorInternalUnexpected, nil))
}

// deadlinePassed reports whether the request's deadline has passed.
func deadlinePassed(ctx context.Context) bool {
	return errors.Is(ctx.Err(), context.DeadlineExceeded)
}

// StatusClientClosedRequest is the status recorded for a request the client
// gave up on before it was answered (the convention nginx started; nobody
// receives it). It keeps such a request apart from a server failure in the
// request line and the metrics.
const StatusClientClosedRequest = 499

// clientGone reports whether the client cancelled the request: closed the
// connection, or a request over HTTP/2 that it reset. The server cancels a
// request's context for nothing else (a shutdown lets requests finish).
func clientGone(ctx context.Context) bool {
	return errors.Is(ctx.Err(), context.Canceled)
}

// writeClientGone records a request whose work failed because the client
// went away. Nothing went wrong in the server and nobody is waiting for the
// answer: the request line (Info) records status 499, and the failure itself
// is detail, at Debug, like a timeout's.
func writeClientGone(ctx context.Context, w http.ResponseWriter, err error) {
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "request cancelled by the client", observability.Err(err))
	w.WriteHeader(StatusClientClosedRequest)
}

// writeTimeout answers a request whose work failed at its deadline with the
// standard timeout answer. The Warn is observability.Timeout's, which sees
// the deadline when the request returns; the failure itself is detail, at
// Debug.
func writeTimeout(ctx context.Context, w http.ResponseWriter, err error) {
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "request stopped at its deadline", observability.Err(err))
	writeJSONError(w, http.StatusGatewayTimeout, "timeout", i18n.RenderContext(ctx, i18n.ErrorTimeoutDeadline, nil))
}

// BindError answers a path or query parameter that the generated router
// could not bind (a malformed uuid or date, 5.0 for an integer). The
// generated default sends err.Error() as text/plain, with Go internals and the
// rejected value. This names the parameter, from the contract, and nothing else.
func BindError(w http.ResponseWriter, r *http.Request, err error) {
	ctx := r.Context()
	name, kind := paramName(err)
	rule, id, data := "parameter", i18n.ErrorInvalidRequestParameterUnreadable, i18n.Data(nil)
	switch {
	case name != "" && kind == "RequiredParamError":
		rule, id, data = "required", i18n.ErrorInvalidRequestNamedParameterRequired, i18n.Data{"Name": name}
	case name != "":
		id, data = i18n.ErrorInvalidRequestNamedParameterUnread, i18n.Data{"Name": name}
	}
	// The binder's own message quotes the rejected value: it is never logged.
	observability.Refused(ctx, http.StatusBadRequest, rule, name, i18n.Render(i18n.English, id, data))
	writeJSONError(w, http.StatusBadRequest, "invalid_request", i18n.RenderContext(ctx, id, data))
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
func NotFound(w http.ResponseWriter, r *http.Request) {
	// The path is never logged: it is raw client input. The request line
	// records the route as "unmatched".
	ctx := r.Context()
	observability.Refused(ctx, http.StatusNotFound, observability.RuleUnknownRoute, "", i18n.Render(i18n.English, i18n.ErrorNotFoundPath, nil))
	writeJSONError(w, http.StatusNotFound, "not_found", i18n.RenderContext(ctx, i18n.ErrorNotFoundPath, nil))
}

// MethodNotAllowed answers a method the contract does not have for a path.
func MethodNotAllowed(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	observability.Refused(ctx, http.StatusMethodNotAllowed, observability.RuleMethodNotAllowed, "", i18n.Render(i18n.English, i18n.ErrorMethodNotAllowedPath, nil))
	writeJSONError(w, http.StatusMethodNotAllowed, "method_not_allowed", i18n.RenderContext(ctx, i18n.ErrorMethodNotAllowedPath, nil))
}

// MaxBody limits request bodies to n bytes. A request that announces more is
// refused with 413 before any handler runs; one that does not announce its
// size is cut off when it reads past the limit (readers see *http.MaxBytesError).
func MaxBody(n int64) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			limitBody(w, r, next, n, i18n.ErrorPayloadTooLargeBody)
		})
	}
}

// limitBody serves r with a body of at most n bytes, or refuses it with 413
// and the message id.
func limitBody(w http.ResponseWriter, r *http.Request, next http.Handler, n int64, id i18n.MessageID) {
	if r.ContentLength > n {
		ctx := r.Context()
		observability.Refused(ctx, http.StatusRequestEntityTooLarge, observability.RuleBodyTooLarge, "", i18n.Render(i18n.English, id, nil))
		writeJSONError(w, http.StatusRequestEntityTooLarge, "payload_too_large", i18n.RenderContext(ctx, id, nil))
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, n)
	next.ServeHTTP(w, r)
}
