// Package api holds the hand-written transport pieces that sit next to the
// generated server code in api/gen.
package api

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/getkin/kin-openapi/routers"
	nethttpmiddleware "github.com/oapi-codegen/nethttp-middleware"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Validator returns middleware that checks every request against the API
// contract (path, query parameters and JSON body) before it reaches a handler.
// A request that does not match, including one for a path or method the
// contract does not have, is answered with the standard Error schema.
//
// Requests whose path is one of outside (or below it) are not validated: they
// are not part of the contract, such as /metrics and /mcp.
func Validator(outside ...string) (func(http.Handler) http.Handler, error) {
	spec, err := gen.GetSpec()
	if err != nil {
		return nil, err
	}
	return ValidatorFor(spec, outside...), nil
}

// ValidatorFor is Validator for an explicit document.
func ValidatorFor(spec *openapi3.T, outside ...string) func(http.Handler) http.Handler {
	return nethttpmiddleware.OapiRequestValidatorWithOptions(spec, &nethttpmiddleware.Options{
		// The document's single server is "/": there is no host to check.
		DoNotValidateServers: true,
		ErrorHandlerWithOpts: writeError,
		Skipper: func(r *http.Request) bool {
			for _, p := range outside {
				if r.URL.Path == p || strings.HasPrefix(r.URL.Path, p+"/") {
					return true
				}
			}
			return false
		},
	})
}

func writeError(ctx context.Context, err error, w http.ResponseWriter, r *http.Request, opts nethttpmiddleware.ErrorHandlerOpts) {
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
	// What the client may read: a description of its own request. Anything
	// that is not a client error (5xx) is logged and answered generically.
	message := err.Error()
	switch status {
	case http.StatusNotFound:
		code = "not_found"
	case http.StatusMethodNotAllowed:
		code = "method_not_allowed"
	case http.StatusUnauthorized:
		code = "unauthorized"
	case http.StatusRequestEntityTooLarge:
		code = "payload_too_large"
		message = "the request body is too large"
	}
	if status >= http.StatusInternalServerError {
		observability.Logger(ctx).ErrorContext(ctx, "request validation failed", "error", err)
		status, code, message = http.StatusInternalServerError, "internal", "internal error"
	}
	writeJSONError(w, status, code, message)
}
