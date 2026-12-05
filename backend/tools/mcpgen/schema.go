package main

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"

	"github.com/getkin/kin-openapi/openapi3"
)

const componentsPrefix = "#/components/schemas/"

// schemaBuilder turns OpenAPI 3.0 schemas into JSON Schema 2020-12, which is
// what MCP clients and the SDK understand. Component schemas that are
// referenced are collected into "$defs".
type schemaBuilder struct {
	components openapi3.Schemas
	defs       map[string]any
	pending    []string
}

func newSchemaBuilder(components openapi3.Schemas) *schemaBuilder {
	return &schemaBuilder{components: components, defs: map[string]any{}}
}

// convert converts one schema (or reference).
func (b *schemaBuilder) convert(ref *openapi3.SchemaRef) (map[string]any, error) {
	raw, err := json.Marshal(ref)
	if err != nil {
		return nil, err
	}
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		return nil, err
	}
	return b.schema(m)
}

// resolveDefs converts every component schema reached so far, and those they
// reach in turn.
func (b *schemaBuilder) resolveDefs() error {
	for len(b.pending) > 0 {
		name := b.pending[0]
		b.pending = b.pending[1:]
		if _, done := b.defs[name]; done {
			continue
		}
		ref, ok := b.components[name]
		if !ok {
			return fmt.Errorf("reference to unknown schema %q", name)
		}
		// Mark before converting so recursive schemas terminate.
		b.defs[name] = nil
		inline := &openapi3.SchemaRef{Value: ref.Value}
		m, err := b.convert(inline)
		if err != nil {
			return fmt.Errorf("schema %q: %w", name, err)
		}
		b.defs[name] = m
	}
	return nil
}

func (b *schemaBuilder) schema(m map[string]any) (map[string]any, error) {
	out := make(map[string]any, len(m))
	readOnly := map[string]bool{} // properties left out of a request
	for k, v := range m {
		switch {
		case k == "$ref":
			s, _ := v.(string)
			if !strings.HasPrefix(s, componentsPrefix) {
				return nil, fmt.Errorf("unsupported reference %q: only %s* is supported", s, componentsPrefix)
			}
			name := strings.TrimPrefix(s, componentsPrefix)
			if _, seen := b.defs[name]; !seen {
				b.pending = append(b.pending, name)
			}
			out[k] = "#/$defs/" + name
		case strings.HasPrefix(k, "x-"):
			// vendor extension: not part of JSON Schema
		case k == "example" || k == "xml" || k == "externalDocs" || k == "discriminator":
			// OpenAPI-only keywords
		case k == "nullable" || k == "exclusiveMinimum" || k == "exclusiveMaximum":
			// handled below
		case k == "properties" || k == "patternProperties":
			props, ok := v.(map[string]any)
			if !ok {
				return nil, fmt.Errorf("%s: not an object", k)
			}
			conv := make(map[string]any, len(props))
			for name, p := range props {
				pm, ok := p.(map[string]any)
				if !ok {
					return nil, fmt.Errorf("%s.%s: not a schema", k, name)
				}
				if k == "properties" && b.isReadOnly(pm) {
					// OpenAPI 3.0: a readOnly property is not sent in a
					// request, even when required, and the validator
					// refuses it. Tool input is always a request.
					readOnly[name] = true
					continue
				}
				c, err := b.schema(pm)
				if err != nil {
					return nil, fmt.Errorf("%s.%s: %w", k, name, err)
				}
				conv[name] = c
			}
			out[k] = conv
		case k == "items" || k == "additionalProperties" || k == "not":
			if sub, ok := v.(map[string]any); ok {
				c, err := b.schema(sub)
				if err != nil {
					return nil, fmt.Errorf("%s: %w", k, err)
				}
				out[k] = c
			} else {
				out[k] = v
			}
		case k == "allOf" || k == "anyOf" || k == "oneOf":
			list, ok := v.([]any)
			if !ok {
				return nil, fmt.Errorf("%s: not a list", k)
			}
			conv := make([]any, len(list))
			for i, e := range list {
				em, ok := e.(map[string]any)
				if !ok {
					return nil, fmt.Errorf("%s[%d]: not a schema", k, i)
				}
				c, err := b.schema(em)
				if err != nil {
					return nil, fmt.Errorf("%s[%d]: %w", k, i, err)
				}
				conv[i] = c
			}
			out[k] = conv
		default:
			out[k] = v
		}
	}

	if req, ok := out["required"].([]any); ok && len(readOnly) > 0 {
		kept := make([]any, 0, len(req))
		for _, r := range req {
			if name, _ := r.(string); !readOnly[name] {
				kept = append(kept, r)
			}
		}
		if len(kept) == 0 {
			delete(out, "required")
		} else {
			out["required"] = kept
		}
	}

	// OpenAPI 3.0 "nullable" becomes a type union.
	if n, _ := m["nullable"].(bool); n {
		switch t := out["type"].(type) {
		case string:
			out["type"] = []any{t, "null"}
		case nil:
			return nil, fmt.Errorf("nullable without a type is not supported")
		}
		if enum, ok := out["enum"].([]any); ok {
			out["enum"] = append(enum, nil)
		}
	}
	// OpenAPI 3.0 boolean exclusive bounds become numeric ones.
	for _, kw := range []struct{ excl, bound string }{
		{"exclusiveMinimum", "minimum"},
		{"exclusiveMaximum", "maximum"},
	} {
		if e, _ := m[kw.excl].(bool); e {
			bound, ok := out[kw.bound]
			if !ok {
				return nil, fmt.Errorf("%s without %s", kw.excl, kw.bound)
			}
			delete(out, kw.bound)
			out[kw.excl] = bound
		} else if _, present := m[kw.excl]; present {
			if _, isBool := m[kw.excl].(bool); !isBool {
				out[kw.excl] = m[kw.excl]
			}
		}
	}
	return out, nil
}

// isReadOnly reports whether a property schema, or the component it
// references, is marked readOnly.
func (b *schemaBuilder) isReadOnly(m map[string]any) bool {
	if ro, _ := m["readOnly"].(bool); ro {
		return true
	}
	if ref, _ := m["$ref"].(string); strings.HasPrefix(ref, componentsPrefix) {
		if c, ok := b.components[strings.TrimPrefix(ref, componentsPrefix)]; ok && c.Value != nil {
			return c.Value.ReadOnly
		}
	}
	return false
}

// marshalSorted marshals with sorted keys and no HTML escaping.
func marshalSorted(v any) (string, error) {
	var sb strings.Builder
	enc := json.NewEncoder(&sb)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(v); err != nil {
		return "", err
	}
	return strings.TrimSuffix(sb.String(), "\n"), nil
}

func sortedKeys[V any](m map[string]V) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}
