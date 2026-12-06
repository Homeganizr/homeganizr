package api

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"unicode"
	"unicode/utf8"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/getkin/kin-openapi/openapi3filter"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// A JSON request body is read once, by the contract validator, with
// decodeStrictJSON. The value it produces is the value that is validated and
// the value the handler receives: openapi3filter keeps it on the request
// (Options.KeepValidatedValue) and the generated strict handler binds it with
// oapi-codegen's runtime.BindJSONBody, which matches member names exactly.
//
// Anything decodeStrictJSON cannot read with certainty is refused (fail
// closed), and the value it accepts reads the same through encoding/json:
// that is what keeps BindJSONBody's fallback (a case-insensitive
// encoding/json decoding of the same bytes, used when the value does not bind)
// from ever seeing anything else. It refuses:
//
//   - text that is not valid UTF-8 (encoding/json silently replaces it);
//   - anything after the first value (encoding/json's Decoder ignores it);
//   - a key given twice in one object (encoding/json keeps the last one);
//   - a number a float64 cannot hold, such as 1e400 (decoding it into an
//     interface fails, which once let a body skip the key check);
//   - nesting deeper than maxJSONDepth;
//   - a key that matches a property of the contract only loosely, ignoring
//     case or "-" and "_" ("NAME", "Kind" with a Kelvin sign, "ſize" with
//     a long s, "na_me"): encoding/json, v1 or v2, would decode it into that
//     property, the last one winning, past the rules the validator checked on
//     the exact key.
const maxJSONDepth = 64

// jsonMediaTypes are the JSON media types openapi3filter registers a decoder
// for. Other "+json" types fall back to the application/json decoder.
var jsonMediaTypes = []string{
	"application/json",
	"application/json-patch+json",
	"application/merge-patch+json",
	"application/ld+json",
	"application/hal+json",
	"application/vnd.api+json",
	"application/problem+json",
}

var registerStrictJSON = sync.OnceFunc(func() {
	for _, mt := range jsonMediaTypes {
		openapi3filter.RegisterBodyDecoder(mt, decodeStrictJSON)
	}
})

// bodyError is a refused JSON body. Its message names no value and no key
// the client chose, only the contract's property names; rule and field are
// what the refusal is logged with. The message is rendered in the request's
// language when answered; Error is the English text.
type bodyError struct {
	rule, field string
	id          i18n.MessageID
	data        i18n.Data
}

func (e *bodyError) Error() string { return i18n.Render(i18n.English, e.id, e.data) }

func refuse(rule string, id i18n.MessageID) error { return &bodyError{rule: rule, id: id} }

// decodeStrictJSON is the openapi3filter body decoder for JSON media types.
func decodeStrictJSON(body io.Reader, _ http.Header, schema *openapi3.SchemaRef, _ openapi3filter.EncodingFn) (any, error) {
	data, err := io.ReadAll(body)
	if err != nil {
		return nil, &openapi3filter.ParseError{Kind: openapi3filter.KindOther, Cause: err}
	}
	value, err := parseStrictJSON(data)
	if err == nil && schema != nil && schema.Value != nil {
		if field := inexactKey(value, []*openapi3.Schema{schema.Value}, ""); field != "" {
			err = &bodyError{
				rule:  "exact_key",
				field: field,
				id:    i18n.ErrorInvalidRequestBodyFieldSpelling,
				data:  i18n.Data{"Field": field},
			}
		}
	}
	if err != nil {
		return nil, &openapi3filter.ParseError{Kind: openapi3filter.KindInvalidFormat, Cause: err}
	}
	return value, nil
}

var (
	errNotJSON       = refuse("not_json", i18n.ErrorInvalidRequestBodyNotJSON)
	errNotUTF8       = refuse("not_utf8", i18n.ErrorInvalidRequestBodyNotUTF8)
	errTrailing      = refuse("trailing_data", i18n.ErrorInvalidRequestBodyTrailingData)
	errDuplicateKey  = refuse("duplicate_key", i18n.ErrorInvalidRequestBodyDuplicateKey)
	errNumberRange   = refuse("number_range", i18n.ErrorInvalidRequestBodyNumberOutOfRange)
	errNestedTooDeep = refuse("too_deep", i18n.ErrorInvalidRequestBodyTooDeep)
)

// parseStrictJSON returns the one JSON value data holds, with numbers as
// json.Number, objects as map[string]any and arrays as []any.
func parseStrictJSON(data []byte) (any, error) {
	if !utf8.Valid(data) {
		return nil, errNotUTF8
	}
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.UseNumber()
	value, err := parseValue(dec, 0)
	if err != nil {
		return nil, err
	}
	if _, err := dec.Token(); !errors.Is(err, io.EOF) {
		return nil, errTrailing
	}
	return value, nil
}

func parseValue(dec *json.Decoder, depth int) (any, error) {
	tok, err := dec.Token()
	if err != nil {
		return nil, errNotJSON
	}
	switch t := tok.(type) {
	case json.Delim:
		if depth >= maxJSONDepth {
			return nil, errNestedTooDeep
		}
		switch t {
		case '{':
			obj := map[string]any{}
			for dec.More() {
				kt, err := dec.Token()
				if err != nil {
					return nil, errNotJSON
				}
				key, ok := kt.(string)
				if !ok {
					return nil, errNotJSON
				}
				if _, dup := obj[key]; dup {
					return nil, errDuplicateKey
				}
				if obj[key], err = parseValue(dec, depth+1); err != nil {
					return nil, err
				}
			}
			if end, err := dec.Token(); err != nil || end != json.Delim('}') {
				return nil, errNotJSON
			}
			return obj, nil
		case '[':
			arr := []any{}
			for dec.More() {
				v, err := parseValue(dec, depth+1)
				if err != nil {
					return nil, err
				}
				arr = append(arr, v)
			}
			if end, err := dec.Token(); err != nil || end != json.Delim(']') {
				return nil, errNotJSON
			}
			return arr, nil
		}
		return nil, errNotJSON
	case json.Number:
		if _, err := strconv.ParseFloat(t.String(), 64); err != nil {
			return nil, errNumberRange
		}
		return t, nil
	case string, bool, nil:
		return t, nil
	}
	return nil, errNotJSON
}

// inexactKey walks a decoded JSON value along the schemas that describe it and
// returns the JSON pointer of the first key that matches a property only
// loosely, or "". The pointer names only what the contract names: properties,
// array indexes, and "*" for a key of an additionalProperties map.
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
				if bad := inexactKey(x[k], sub, ptr+"/"+pointerToken(k)); bad != "" {
					return bad
				}
				continue
			}
			if name := looseMatch(schemas, k); name != "" {
				return ptr + "/" + pointerToken(name)
			}
			if len(extra) > 0 {
				if bad := inexactKey(x[k], extra, ptr+"/*"); bad != "" {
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

// A key matches a property loosely when a JSON decoder that matches names
// without regard to case could take one for the other. The test is
// deliberately wider than any one decoder: Unicode simple case folding
// (encoding/json v1, and strings.EqualFold), lower and upper case mappings,
// and the same again with "-" and "_" removed (encoding/json v2's
// case-insensitive matching). foldKey maps every name in such a relation to
// the same string, so a schema's properties are indexed by it once
// (see looseIndexFor) and each key of a body costs one fold and one lookup.

// foldRune is the smallest rune reachable from r through simple folding and
// the lower and upper case mappings, repeated: every rune a decoder could
// take for r maps to the same foldRune. Chains are followed to their end, so
// the relation is a little wider than pairs of looselyEqual names; that only
// refuses more, never less.
func foldRune(r rune) rune {
	if r < foldTableSize {
		return foldTable[r]
	}
	return computeFoldRune(r)
}

const foldTableSize = 128

var foldTable = func() (t [foldTableSize]rune) {
	for r := range t {
		t[r] = computeFoldRune(rune(r))
	}
	return t
}()

func computeFoldRune(r rune) rune {
	var seen [8]rune
	set := append(seen[:0], r)
	least := r
	for i := 0; i < len(set); i++ {
		x := set[i]
		next := [...]rune{unicode.ToLower(x), unicode.ToUpper(x), unicode.SimpleFold(x)}
		for _, n := range next {
			if !slices.Contains(set, n) {
				set = append(set, n)
				least = min(least, n)
			}
		}
		// the rest of x's simple folding orbit
		for o := unicode.SimpleFold(x); o != x; o = unicode.SimpleFold(o) {
			if !slices.Contains(set, o) {
				set = append(set, o)
				least = min(least, o)
			}
		}
	}
	return least
}

// foldKey returns s with every rune replaced by its foldRune; with strip,
// "-" and "_" are dropped first. A string that is not valid UTF-8 keeps its
// invalid bytes as they are (the body is checked to be UTF-8 before this).
func foldKey(s string, strip bool) string {
	var b strings.Builder
	b.Grow(len(s))
	for _, r := range s {
		if strip && (r == '-' || r == '_') {
			continue
		}
		b.WriteRune(foldRune(r))
	}
	return b.String()
}

// looseIndex holds, for one schema, its property names by folded form: whole,
// and with the delimiters removed. The smallest name wins a tie, so the
// answer does not depend on map order.
type looseIndex struct {
	whole, stripped map[string]string
}

var (
	looseIndexes sync.Map     // *openapi3.Schema -> *looseIndex
	looseBuilds  atomic.Int64 // how many indexes were built (tests)
)

// looseIndexFor returns the schema's index, building it on first use. A
// contract is read once and its schemas live as long as the process, so the
// cache holds one small index per schema that has properties.
func looseIndexFor(s *openapi3.Schema) *looseIndex {
	if v, ok := looseIndexes.Load(s); ok {
		return v.(*looseIndex)
	}
	idx := &looseIndex{whole: map[string]string{}, stripped: map[string]string{}}
	for name := range s.Properties {
		for _, e := range []struct {
			m     map[string]string
			strip bool
		}{{idx.whole, false}, {idx.stripped, true}} {
			f := foldKey(name, e.strip)
			if old, ok := e.m[f]; !ok || name < old {
				e.m[f] = name
			}
		}
	}
	v, loaded := looseIndexes.LoadOrStore(s, idx)
	if !loaded {
		looseBuilds.Add(1)
	}
	return v.(*looseIndex)
}

// looseMatch returns the property of one of the schemas that the key matches
// loosely (the smallest such name), or "".
func looseMatch(schemas []*openapi3.Schema, key string) string {
	var whole, stripped string
	folded := false
	best, found := "", false
	for _, s := range schemas {
		if len(s.Properties) == 0 {
			continue
		}
		if !folded {
			whole, stripped, folded = foldKey(key, false), foldKey(key, true), true
		}
		idx := looseIndexFor(s)
		for _, hit := range [...]struct {
			m map[string]string
			f string
		}{{idx.whole, whole}, {idx.stripped, stripped}} {
			if name, ok := hit.m[hit.f]; ok && (!found || name < best) {
				best, found = name, true
			}
		}
	}
	return best
}

// pointerToken escapes a JSON pointer reference token (RFC 6901).
func pointerToken(s string) string {
	return strings.NewReplacer("~", "~0", "/", "~1").Replace(s)
}

// contractPointer turns a JSON pointer into a value described by schema into
// one that names only what the contract names: a token that is not a
// property of the schema at that point (a key of an additionalProperties map,
// or an unknown key) becomes "*".
func contractPointer(schema *openapi3.Schema, tokens []string) string {
	var b strings.Builder
	schemas := []*openapi3.Schema{schema}
	for _, tok := range tokens {
		schemas = flatten(schemas)
		var next []*openapi3.Schema
		named := false
		for _, s := range schemas {
			if p, ok := s.Properties[tok]; ok && p != nil && p.Value != nil {
				next, named = append(next, p.Value), true
			}
		}
		if !named {
			if _, err := strconv.Atoi(tok); err == nil {
				for _, s := range schemas {
					if s.Items != nil && s.Items.Value != nil {
						next, named = append(next, s.Items.Value), true
					}
				}
			}
		}
		if named {
			b.WriteString("/" + pointerToken(tok))
		} else {
			b.WriteString("/*")
			for _, s := range schemas {
				if ap := s.AdditionalProperties.Schema; ap != nil && ap.Value != nil {
					next = append(next, ap.Value)
				}
			}
		}
		schemas = next
	}
	return b.String()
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
