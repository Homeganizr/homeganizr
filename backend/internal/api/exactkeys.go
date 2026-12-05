package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"slices"
	"strconv"
	"strings"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/getkin/kin-openapi/routers"
	"github.com/getkin/kin-openapi/routers/gorillamux"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// ExactKeys returns middleware that refuses a JSON request body with a
// property name that matches a property of the contract only when case is
// ignored ("NAME" for "name").
//
// The contract validator compares property names exactly, but Go's
// encoding/json, which decodes the body into the request object afterwards,
// matches them case-insensitively, the last match winning. Without this check
// {"name":"ok","NAME":"<anything>"} passes validation on "name" and decodes
// "<anything>" into the field, past maxLength, enum, pattern and format.
//
// It works from the contract, so every operation, present and future, is
// covered without anything to remember.
func ExactKeys(spec *openapi3.T) (func(http.Handler) http.Handler, error) {
	router, err := gorillamux.NewRouter(spec)
	if err != nil {
		return nil, fmt.Errorf("exact keys: %w", err)
	}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			schema := jsonBodySchema(router, r)
			if schema == nil || r.Body == nil || r.Body == http.NoBody {
				next.ServeHTTP(w, r)
				return
			}
			data, err := io.ReadAll(r.Body)
			_ = r.Body.Close()
			if err != nil {
				RequestError(w, r, err)
				return
			}
			r.Body = io.NopCloser(bytes.NewReader(data))
			var body any
			if json.Unmarshal(data, &body) != nil {
				// Not JSON: the validator and the decoder answer that.
				next.ServeHTTP(w, r)
				return
			}
			if field := inexactKey(body, []*openapi3.Schema{schema}, ""); field != "" {
				ctx := r.Context()
				message := fmt.Sprintf("the request body field %q must be spelled exactly as in the contract", field)
				observability.Logger(ctx).WarnContext(ctx, "request rejected by validation", "status", http.StatusBadRequest, "reason", message)
				writeJSONError(w, http.StatusBadRequest, "invalid_request", message)
				return
			}
			next.ServeHTTP(w, r)
		})
	}, nil
}

// jsonBodySchema returns the JSON request body schema of the operation r
// is for, or nil.
func jsonBodySchema(router routers.Router, r *http.Request) *openapi3.Schema {
	route, _, err := router.FindRoute(r)
	if err != nil || route.Operation == nil {
		return nil
	}
	rb := route.Operation.RequestBody
	if rb == nil || rb.Value == nil {
		return nil
	}
	mt := rb.Value.Content.Get(jsonContentType)
	if mt == nil || mt.Schema == nil {
		return nil
	}
	return mt.Schema.Value
}

const jsonContentType = "application/json"

// inexactKey walks a decoded JSON value along the schemas that describe it and
// returns the JSON pointer, spelled as in the contract, of the first property
// given in a different case, or "".
func inexactKey(v any, schemas []*openapi3.Schema, ptr string) string {
	schemas = flatten(schemas)
	switch x := v.(type) {
	case map[string]any:
		props := map[string][]*openapi3.Schema{}
		var extra []*openapi3.Schema
		for _, s := range schemas {
			for name, p := range s.Properties {
				if p != nil && p.Value != nil {
					props[name] = append(props[name], p.Value)
				}
			}
			if ap := s.AdditionalProperties.Schema; ap != nil && ap.Value != nil {
				extra = append(extra, ap.Value)
			}
		}
		keys := make([]string, 0, len(x))
		for k := range x {
			keys = append(keys, k)
		}
		slices.Sort(keys)
		for _, k := range keys {
			if sub, ok := props[k]; ok {
				if bad := inexactKey(x[k], sub, ptr+"/"+k); bad != "" {
					return bad
				}
				continue
			}
			for name := range props {
				if strings.EqualFold(name, k) {
					return ptr + "/" + name
				}
			}
			if len(extra) > 0 {
				if bad := inexactKey(x[k], extra, ptr+"/"+k); bad != "" {
					return bad
				}
			}
		}
	case []any:
		var items []*openapi3.Schema
		for _, s := range schemas {
			if s.Items != nil && s.Items.Value != nil {
				items = append(items, s.Items.Value)
			}
		}
		for i, e := range x {
			if bad := inexactKey(e, items, ptr+"/"+strconv.Itoa(i)); bad != "" {
				return bad
			}
		}
	}
	return ""
}

// flatten adds the schemas reached through allOf, anyOf and oneOf: a property
// declared in any of them is a property of the value.
func flatten(schemas []*openapi3.Schema) []*openapi3.Schema {
	var out []*openapi3.Schema
	seen := map[*openapi3.Schema]bool{}
	var add func(s *openapi3.Schema)
	add = func(s *openapi3.Schema) {
		if s == nil || seen[s] {
			return
		}
		seen[s] = true
		out = append(out, s)
		for _, list := range []openapi3.SchemaRefs{s.AllOf, s.AnyOf, s.OneOf} {
			for _, ref := range list {
				if ref != nil {
					add(ref.Value)
				}
			}
		}
	}
	for _, s := range schemas {
		add(s)
	}
	return out
}
