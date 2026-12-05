// Package api holds the hand-written transport pieces that sit next to the
// generated server code in api/gen: the pipeline every operation goes
// through, contract validation, and the client-safe error answers.
package api

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"mime"
	"net/http"
	"net/url"
	"strings"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/getkin/kin-openapi/openapi3filter"
	"github.com/getkin/kin-openapi/routers"
	"github.com/go-chi/chi/v5"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// operationKey marks a request built for one operation.
type operationKey struct{}

// WithOperation marks ctx as carrying a request built for the operation with
// this operationId (an MCP tool call). The pipeline refuses the request if
// it routes to any other operation: a path argument equal to a static
// segment of a sibling route ("all" in /tokens/{tokenId} next to /tokens/all)
// must not reach that sibling.
func WithOperation(ctx context.Context, operationID string) context.Context {
	return context.WithValue(ctx, operationKey{}, operationID)
}

func operationFrom(ctx context.Context) (string, bool) {
	id, ok := ctx.Value(operationKey{}).(string)
	return id, ok
}

// contract checks a request against the operation the pipeline's router
// chose for it, and against no other: the router decides once, and the
// validator, the binding and the handler all follow that decision.
type contract struct {
	routes  map[string]*routers.Route // by "METHOD /path/{template}"
	options *openapi3filter.Options
}

func newContract(spec *openapi3.T) *contract {
	registerStrictJSON()
	c := &contract{
		routes: map[string]*routers.Route{},
		// The validated value is what the handler binds (see strictjson.go).
		options: &openapi3filter.Options{KeepValidatedValue: true},
	}
	for path, item := range spec.Paths.Map() {
		for method, op := range item.Operations() {
			c.routes[method+" "+path] = &routers.Route{Spec: spec, Path: path, PathItem: item, Method: method, Operation: op}
		}
	}
	return c
}

// middleware runs after routing, around each operation: path, query
// parameters and body against the contract. A request that does not match is
// answered with the standard Error schema.
func (c *contract) middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := r.Context()
		rctx := chi.RouteContext(ctx)
		var pattern string
		if rctx != nil && len(rctx.RoutePatterns) > 0 {
			pattern = rctx.RoutePatterns[len(rctx.RoutePatterns)-1]
		}
		route := c.routes[r.Method+" "+pattern]
		if route == nil {
			// A route the router has and the contract does not: never let it
			// through unchecked.
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "route not in the contract",
				slog.String(observability.KeyMethod, observability.MethodLabel(r.Method)), slog.String(observability.KeyRoute, pattern))
			writeJSONError(w, http.StatusInternalServerError, "internal", "internal error")
			return
		}
		if want, ok := operationFrom(ctx); ok && !sameOperation(want, route.Operation.OperationID) {
			message := "the path arguments lead to another operation"
			observability.Refused(ctx, http.StatusBadRequest, "other_operation", "", message)
			writeJSONError(w, http.StatusBadRequest, "invalid_request", message)
			return
		}
		// The API takes JSON bodies only (see strictjson.go). A body without
		// a Content-Type is left to the validator, which refuses it too.
		if ct := r.Header.Get("Content-Type"); ct != "" && hasBody(r) && !isJSONContentType(ct) {
			message := "the request body must be JSON (Content-Type: application/json)"
			observability.Refused(ctx, http.StatusUnsupportedMediaType, observability.RuleContentType, "", message)
			writeJSONError(w, http.StatusUnsupportedMediaType, "unsupported_media_type", message)
			return
		}
		params := map[string]string{}
		if rctx != nil {
			for i, name := range rctx.URLParams.Keys {
				v := rctx.URLParams.Values[i]
				// The values are the generated binder's: chi routes on the
				// escaped path when there is one, and the binder unescapes it.
				if r.URL.RawPath != "" {
					u, err := url.PathUnescape(v)
					if err != nil {
						BindError(w, r, err)
						return
					}
					v = u
				}
				params[name] = v
			}
		}
		err := openapi3filter.ValidateRequest(ctx, &openapi3filter.RequestValidationInput{
			Request:     r,
			PathParams:  params,
			QueryParams: r.URL.Query(),
			Route:       route,
			Options:     c.options,
		})
		if err != nil {
			status := http.StatusInternalServerError
			var secErr *openapi3filter.SecurityRequirementsError
			var reqErr *openapi3filter.RequestError
			switch {
			case errors.As(err, &secErr):
				status = http.StatusUnauthorized
			case errors.As(err, &reqErr):
				status = http.StatusBadRequest
			}
			writeError(ctx, err, w, status)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func hasBody(r *http.Request) bool {
	return r.Body != nil && r.Body != http.NoBody
}

// isJSONContentType reports whether a Content-Type names a JSON media type:
// application/json or application/...+json, parameters and case aside. A value
// that does not parse is not JSON.
func isJSONContentType(ct string) bool {
	mt, _, err := mime.ParseMediaType(ct)
	if err != nil {
		return false
	}
	return mt == "application/json" || (strings.HasPrefix(mt, "application/") && strings.HasSuffix(mt, "+json"))
}

// sameOperation compares operationIds. oapi-codegen's embedded copy of the
// contract carries them as Go names ("GetHealth" for "getHealth"), so the
// first letter is compared without regard to case. mcpgen accepts only
// lowerCamelCase ids, and two ids that differ only there would give two
// tools the same name, which it refuses.
func sameOperation(a, b string) bool {
	if a == "" || b == "" {
		return a == b
	}
	return strings.EqualFold(a[:1], b[:1]) && a[1:] == b[1:]
}

func writeError(ctx context.Context, err error, w http.ResponseWriter, status int) {
	code := "invalid_request"
	var tooLarge *http.MaxBytesError
	if errors.As(err, &tooLarge) {
		status = http.StatusRequestEntityTooLarge
	}
	if status >= http.StatusInternalServerError {
		// Not a refusal: the validator itself failed. Its error is about the
		// contract, not the request, so it is logged whole.
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "request validation failed", observability.Err(err))
		writeJSONError(w, http.StatusInternalServerError, "internal", "internal error")
		return
	}
	var ref refusal
	switch status {
	case http.StatusUnauthorized:
		code, ref = "unauthorized", refusal{rule: "unauthorized", message: "authentication is required"}
	case http.StatusRequestEntityTooLarge:
		code, ref = "payload_too_large", refusal{rule: observability.RuleBodyTooLarge, message: "the request body is too large"}
	default:
		ref = describe(err)
	}
	// kin-openapi's own message carries the schema and the rejected value: it
	// is never sent and never logged, at any level.
	observability.Refused(ctx, status, ref.rule, ref.field, ref.message)
	writeJSONError(w, status, code, ref.message)
}

// refusal is what a refused request is answered and logged with: the rule it
// broke, the field it is about (a JSON pointer into the body, or a parameter
// name) and the client-safe message. None of it quotes the request.
type refusal struct{ rule, field, message string }

// describe says which part of the request broke which rule of the contract,
// and nothing else: no schema, no value, no name the client chose.
func describe(err error) refusal {
	var be *bodyError
	if errors.As(err, &be) {
		return refusal{rule: be.rule, field: be.field, message: be.message}
	}
	where, field := "the request", ""
	var schema *openapi3.Schema
	var re *openapi3filter.RequestError
	if errors.As(err, &re) {
		switch {
		case re.Parameter != nil:
			where, field = fmt.Sprintf("%s parameter %q", re.Parameter.In, re.Parameter.Name), re.Parameter.Name
			if re.Parameter.Schema != nil {
				schema = re.Parameter.Schema.Value
			}
		case re.RequestBody != nil:
			where = "the request body"
			if re.Input != nil && re.Input.Request != nil {
				if mt := re.RequestBody.Content.Get(re.Input.Request.Header.Get("Content-Type")); mt != nil && mt.Schema != nil {
					schema = mt.Schema.Value
				}
			}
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
			if schema == nil {
				schema = &openapi3.Schema{}
			}
			pointer := contractPointer(schema, p)
			where += fmt.Sprintf(" field %q", pointer)
			if field == "" {
				field = pointer
			} else {
				field += pointer
			}
		}
		if se.SchemaField != "" {
			return refusal{rule: se.SchemaField, field: field, message: fmt.Sprintf("%s does not satisfy %q", where, se.SchemaField)}
		}
		return refusal{rule: "contract", field: field, message: where + " does not match the contract"}
	}
	var pe *openapi3filter.ParseError
	switch {
	case errors.Is(err, openapi3filter.ErrInvalidRequired):
		return refusal{rule: "required", field: field, message: where + " is required"}
	case errors.Is(err, openapi3filter.ErrInvalidEmptyValue):
		return refusal{rule: "not_empty", field: field, message: where + " must not be empty"}
	case errors.As(err, &pe):
		return refusal{rule: "parse", field: field, message: where + " could not be parsed"}
	case re != nil && re.RequestBody != nil:
		return refusal{rule: "body_decode", field: field, message: where + " could not be decoded"}
	}
	return refusal{rule: "contract", field: field, message: where + " does not match the contract"}
}
