// Package api holds the hand-written transport pieces that sit next to the
// generated server code in api/gen: the pipeline every operation goes
// through, contract validation, and the client-safe error answers.
package api

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/getkin/kin-openapi/openapi3filter"
	"github.com/getkin/kin-openapi/routers"
	nethttpmiddleware "github.com/oapi-codegen/nethttp-middleware"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// ValidatorFor returns middleware that checks a request against the contract
// (path, query parameters and JSON body) before it reaches a handler. A
// request that does not match is answered with the standard Error schema.
func ValidatorFor(spec *openapi3.T) func(http.Handler) http.Handler {
	return nethttpmiddleware.OapiRequestValidatorWithOptions(spec, &nethttpmiddleware.Options{
		// The document's single server is "/": there is no host to check.
		DoNotValidateServers: true,
		ErrorHandlerWithOpts: writeError,
	})
}

func writeError(ctx context.Context, err error, w http.ResponseWriter, _ *http.Request, opts nethttpmiddleware.ErrorHandlerOpts) {
	status := opts.StatusCode
	code := "invalid_request"
	// The middleware suggests 404 for a known path used with an unknown method.
	if errors.Is(err, routers.ErrMethodNotAllowed) {
		status = http.StatusMethodNotAllowed
	}
	var tooLarge *http.MaxBytesError
	if errors.As(err, &tooLarge) {
		status = http.StatusRequestEntityTooLarge
	}
	if status >= http.StatusInternalServerError {
		observability.Logger(ctx).ErrorContext(ctx, "request validation failed", "error", err)
		writeJSONError(w, http.StatusInternalServerError, "internal", "internal error")
		return
	}
	var message string
	switch status {
	case http.StatusNotFound:
		code, message = "not_found", "no such path"
	case http.StatusMethodNotAllowed:
		code, message = "method_not_allowed", "this method is not allowed on this path"
	case http.StatusUnauthorized:
		code, message = "unauthorized", "authentication is required"
	case http.StatusRequestEntityTooLarge:
		code, message = "payload_too_large", "the request body is too large"
	default:
		message = describe(err)
	}
	// kin-openapi's own message carries the schema and the rejected value: it
	// is kept for the debug log, never sent, never logged above debug.
	observability.Logger(ctx).WarnContext(ctx, "request rejected by validation", "status", status, "reason", message)
	observability.Logger(ctx).DebugContext(ctx, "request rejected by validation", "error", err)
	writeJSONError(w, status, code, message)
}

// describe says which part of the request broke which rule of the contract,
// and nothing else: no schema, no value.
func describe(err error) string {
	where := "the request"
	var re *openapi3filter.RequestError
	if errors.As(err, &re) {
		switch {
		case re.Parameter != nil:
			where = fmt.Sprintf("%s parameter %q", re.Parameter.In, re.Parameter.Name)
		case re.RequestBody != nil:
			where = "the request body"
		}
	}
	var se *openapi3.SchemaError
	if errors.As(err, &se) {
		// allOf, anyOf, oneOf and not wrap the error of the branch that
		// failed: describe the innermost one, which names the field.
		for {
			var inner *openapi3.SchemaError
			if se.Origin == nil || !errors.As(se.Origin, &inner) || inner == se {
				break
			}
			se = inner
		}
		if p := se.JSONPointer(); len(p) > 0 {
			where += fmt.Sprintf(" field %q", "/"+strings.Join(p, "/"))
		}
		if se.SchemaField != "" {
			return fmt.Sprintf("%s does not satisfy %q", where, se.SchemaField)
		}
		return where + " does not match the contract"
	}
	var pe *openapi3filter.ParseError
	switch {
	case errors.Is(err, openapi3filter.ErrInvalidRequired):
		return where + " is required"
	case errors.Is(err, openapi3filter.ErrInvalidEmptyValue):
		return where + " must not be empty"
	case errors.As(err, &pe):
		return where + " could not be parsed"
	case re != nil && re.RequestBody != nil:
		return where + " could not be decoded"
	}
	return where + " does not match the contract"
}
