package main

import (
	"bytes"
	"fmt"
	"go/format"
	"mime"
	"net/http"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"github.com/getkin/kin-openapi/openapi3"
)

// Options configures the generated file.
type Options struct {
	Package string // package clause of the generated file
	// RuntimeImport is the import path of the MCP runtime package (the one
	// that declares Tool). Empty means the generated file is part of that
	// package and declares the unexported generatedTools; otherwise it
	// imports it and declares an exported Tools.
	RuntimeImport string
}

const (
	extension = "x-mcp"
	jsonType  = "application/json"
	maxName   = 64 // MCP tool names are limited to 64 characters
)

var operationIDPattern = regexp.MustCompile(`^[a-z][a-zA-Z0-9]*$`)

type tool struct {
	name        string // snake_case tool name
	operationID string
	description string
	inputSchema string
	readOnly    bool // GET and HEAD operations change nothing
	method      string
	path        string // the contract's path template
	pathParams  []string
	queryParams []string
	body        bool
}

// Generate reads the OpenAPI document at specPath and returns the source of
// the generated tools file. It fails, naming the operation, on anything it
// cannot represent faithfully.
func Generate(specPath string, opts Options) ([]byte, error) {
	loader := openapi3.NewLoader()
	doc, err := loader.LoadFromFile(specPath)
	if err != nil {
		return nil, fmt.Errorf("load %s: %w", specPath, err)
	}
	var comps openapi3.Schemas
	if doc.Components != nil {
		comps = doc.Components.Schemas
	}

	var tools []tool
	byName := map[string]string{}
	paths := doc.Paths.Map()
	for _, p := range sortedKeys(paths) {
		item := paths[p]
		ops := item.Operations()
		methods := make([]string, 0, len(ops))
		for m := range ops {
			methods = append(methods, m)
		}
		sort.Strings(methods)
		for _, method := range methods {
			op := ops[method]
			where := method + " " + p
			// Whatever MCP does with the operation: the pipeline serves it.
			if err := checkBodyTypes(op); err != nil {
				return nil, fmt.Errorf("%s: %w", where, err)
			}
			skip, err := optedOut(op)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", where, err)
			}
			if skip {
				continue
			}
			t, err := buildTool(method, p, op, item.Parameters, comps)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", where, err)
			}
			if other := shadowedBy(method, p, paths); other != "" {
				return nil, fmt.Errorf("%s: a path argument could reach %s %s instead (the router prefers static segments): rename one of the paths, or mark this operation \"%s: false\"", where, method, other, extension)
			}
			if prev, dup := byName[t.name]; dup {
				return nil, fmt.Errorf("%s: tool name %q is already used by %s", where, t.name, prev)
			}
			byName[t.name] = where
			tools = append(tools, t)
		}
	}
	sort.Slice(tools, func(i, j int) bool { return tools[i].name < tools[j].name })
	return render(opts, tools)
}

// checkBodyTypes refuses a request body that is not JSON, for every
// operation, opted out of MCP or not. The pipeline reads a JSON body once,
// strictly, and the handler receives that validated value; a form or
// multipart body would be read a second time by the generated handler, which
// merges in the query string and so skips the contract's rules. The pipeline
// refuses such bodies with 415, so a contract that declares one could never
// be served.
func checkBodyTypes(op *openapi3.Operation) error {
	if op.RequestBody == nil || op.RequestBody.Value == nil {
		return nil
	}
	for _, ct := range sortedKeys(op.RequestBody.Value.Content) {
		mt, _, err := mime.ParseMediaType(ct)
		if err != nil || (mt != jsonType && (!strings.HasPrefix(mt, "application/") || !strings.HasSuffix(mt, "+json"))) {
			return fmt.Errorf("request body content type %q is not JSON: the API takes JSON request bodies only, because the pipeline validates the one JSON value the handler receives and refuses every other body with 415", ct)
		}
	}
	return nil
}

// shadowedBy returns another path of the contract with an operation for
// method that a request built from path's template could reach, or "". A
// tool fills the template's parameters with its arguments, and the router
// prefers a static segment to a parameter: with GET /tokens/{tokenId} and
// GET /tokens/all, the argument "all" would reach the second operation, even
// one kept off MCP. The pipeline refuses such a call at run time as well;
// this keeps such a pair out of the contract to begin with.
func shadowedBy(method, path string, paths map[string]*openapi3.PathItem) string {
	if !strings.Contains(path, "{") {
		return "" // no argument goes into the path
	}
	segs := strings.Split(path, "/")
	for _, other := range sortedKeys(paths) {
		if other == path || paths[other].GetOperation(method) == nil {
			continue
		}
		os := strings.Split(other, "/")
		if len(os) != len(segs) {
			continue
		}
		// Some request matches both, and at the first segment where they
		// differ the other path is static where this one takes an argument.
		overlap, preferred, decided := true, false, false
		for i := range segs {
			a, b := segs[i], os[i]
			ap, bp := strings.Contains(a, "{"), strings.Contains(b, "{")
			if a == b || (ap && bp) {
				continue
			}
			if !ap && !bp {
				overlap = false
				break
			}
			if !decided {
				preferred, decided = ap && !bp, true
			}
		}
		if overlap && preferred {
			return other
		}
	}
	return ""
}

// optedOut reports whether the operation is marked "x-mcp: false".
func optedOut(op *openapi3.Operation) (bool, error) {
	v, ok := op.Extensions[extension]
	if !ok {
		return false, nil
	}
	b, ok := v.(bool)
	if !ok {
		return false, fmt.Errorf("%s must be true or false, got %v", extension, v)
	}
	return !b, nil
}

func buildTool(method, path string, op *openapi3.Operation, pathParams openapi3.Parameters, comps openapi3.Schemas) (tool, error) {
	if op.OperationID == "" {
		return tool{}, fmt.Errorf("missing operationId (add one, or mark the operation \"%s: false\")", extension)
	}
	if !operationIDPattern.MatchString(op.OperationID) {
		return tool{}, fmt.Errorf("operationId %q must be lowerCamelCase letters and digits", op.OperationID)
	}
	t := tool{
		name:        snakeCase(op.OperationID),
		operationID: op.OperationID,
		readOnly:    method == http.MethodGet || method == http.MethodHead,
		method:      method,
		path:        path,
	}
	if len(t.name) > maxName {
		return tool{}, fmt.Errorf("tool name %q is longer than %d characters", t.name, maxName)
	}

	summary, desc := strings.TrimSpace(op.Summary), strings.TrimSpace(op.Description)
	switch {
	case summary == "" && desc == "":
		return tool{}, fmt.Errorf("operation has neither a summary nor a description (tools need one)")
	case desc == "":
		t.description = summary
	case summary == "":
		t.description = desc
	default:
		t.description = summary + "\n\n" + desc
	}

	if err := checkResponses(op); err != nil {
		return tool{}, err
	}

	b := newSchemaBuilder(comps)
	props := map[string]any{}
	var required []string

	// Operation-level parameters override path-level ones with the same name and location.
	merged := map[string]*openapi3.Parameter{}
	for _, list := range []openapi3.Parameters{pathParams, op.Parameters} {
		for _, pr := range list {
			merged[pr.Value.In+":"+pr.Value.Name] = pr.Value
		}
	}
	seen := map[string]string{}
	for _, key := range sortedKeys(merged) {
		pv := merged[key]
		if pv.In != openapi3.ParameterInPath && pv.In != openapi3.ParameterInQuery {
			return tool{}, fmt.Errorf("parameter %q is in %q: only path and query parameters are supported", pv.Name, pv.In)
		}
		lower := strings.ToLower(pv.Name)
		if lower == "body" {
			return tool{}, fmt.Errorf("parameter name %q is reserved by the generated tool input (\"body\" holds the request body)", pv.Name)
		}
		if other, dup := seen[lower]; dup {
			return tool{}, fmt.Errorf("parameters %q and %q clash (names are matched case-insensitively)", other, pv.Name)
		}
		seen[lower] = pv.Name
		if pv.Schema == nil {
			return tool{}, fmt.Errorf("parameter %q has no schema (content-based parameters are not supported)", pv.Name)
		}
		if err := checkSerialization(pv); err != nil {
			return tool{}, fmt.Errorf("parameter %q: %w", pv.Name, err)
		}
		s, err := b.convert(pv.Schema)
		if err != nil {
			return tool{}, fmt.Errorf("parameter %q: %w", pv.Name, err)
		}
		if _, has := s["description"]; !has && pv.Description != "" {
			s["description"] = pv.Description
		}
		props[pv.Name] = s
		if pv.Required || pv.In == openapi3.ParameterInPath {
			required = append(required, pv.Name)
		}
		if pv.In == openapi3.ParameterInQuery {
			t.queryParams = append(t.queryParams, pv.Name)
		} else {
			t.pathParams = append(t.pathParams, pv.Name)
		}
	}

	if rb := op.RequestBody; rb != nil && rb.Value != nil {
		for ct := range rb.Value.Content {
			if ct != jsonType {
				return tool{}, fmt.Errorf("request body content type %q is not supported: only %s", ct, jsonType)
			}
		}
		mt := rb.Value.Content[jsonType]
		if mt == nil || mt.Schema == nil {
			return tool{}, fmt.Errorf("request body has no %s schema", jsonType)
		}
		s, err := b.convert(mt.Schema)
		if err != nil {
			return tool{}, fmt.Errorf("request body: %w", err)
		}
		if _, has := s["description"]; !has && rb.Value.Description != "" {
			s["description"] = rb.Value.Description
		}
		props["body"] = s
		t.body = true
		if rb.Value.Required {
			required = append(required, "body")
		}
	}

	if err := b.resolveDefs(); err != nil {
		return tool{}, err
	}
	input := map[string]any{
		"type":                 "object",
		"additionalProperties": false,
	}
	if len(props) > 0 {
		input["properties"] = props
	}
	if len(required) > 0 {
		sort.Strings(required)
		input["required"] = required
	}
	if len(b.defs) > 0 {
		input["$defs"] = b.defs
	}
	js, err := marshalSorted(input)
	if err != nil {
		return tool{}, err
	}
	t.inputSchema = js
	return t, nil
}

// checkSerialization accepts the parameters a tool argument can be turned
// into faithfully: scalars in the path (style simple), and scalars or arrays
// of scalars in the query (style form, exploded), which are the defaults.
func checkSerialization(pv *openapi3.Parameter) error {
	v := pv.Schema.Value
	if v == nil {
		return fmt.Errorf("schema is not resolved")
	}
	scalar := func(s *openapi3.Schema) bool {
		return s != nil && s.Type != nil && len(s.Type.Slice()) == 1 &&
			(s.Type.Is(openapi3.TypeString) || s.Type.Is(openapi3.TypeInteger) ||
				s.Type.Is(openapi3.TypeNumber) || s.Type.Is(openapi3.TypeBoolean))
	}
	switch pv.In {
	case openapi3.ParameterInPath:
		if pv.Style != "" && pv.Style != openapi3.SerializationSimple {
			return fmt.Errorf("style %q is not supported: only %q", pv.Style, openapi3.SerializationSimple)
		}
		if !scalar(v) {
			return fmt.Errorf("only string, integer, number and boolean path parameters are supported")
		}
	case openapi3.ParameterInQuery:
		if pv.Style != "" && pv.Style != openapi3.SerializationForm {
			return fmt.Errorf("style %q is not supported: only %q", pv.Style, openapi3.SerializationForm)
		}
		if pv.Explode != nil && !*pv.Explode {
			return fmt.Errorf("explode: false is not supported")
		}
		if v.Type != nil && v.Type.Is(openapi3.TypeArray) {
			if v.Items == nil || !scalar(v.Items.Value) {
				return fmt.Errorf("only arrays of string, integer, number or boolean are supported")
			}
		} else if !scalar(v) {
			return fmt.Errorf("only string, integer, number, boolean and arrays of them are supported in the query")
		}
	}
	return nil
}

// checkResponses rejects responses whose body is not JSON, since tool output
// is the JSON body.
func checkResponses(op *openapi3.Operation) error {
	if op.Responses == nil {
		return nil
	}
	for code, r := range op.Responses.Map() {
		if r.Value == nil {
			continue
		}
		for ct := range r.Value.Content {
			if ct != jsonType {
				return fmt.Errorf("response %s has content type %q: only %s is supported", code, ct, jsonType)
			}
		}
		if _, err := strconv.Atoi(code); err != nil && code != "default" && !strings.HasSuffix(strings.ToUpper(code), "XX") {
			return fmt.Errorf("unsupported response code %q", code)
		}
	}
	return nil
}

var (
	camelBoundary = regexp.MustCompile(`([a-z0-9])([A-Z])`)
	acronym       = regexp.MustCompile(`([A-Z]+)([A-Z][a-z])`)
)

// snakeCase turns "listTasksByID" into "list_tasks_by_id".
func snakeCase(s string) string {
	s = acronym.ReplaceAllString(s, "${1}_${2}")
	s = camelBoundary.ReplaceAllString(s, "${1}_${2}")
	return strings.ToLower(s)
}

// goString returns a Go string literal, raw when that is faithful.
func goString(s string) string {
	if strings.ContainsAny(s, "`\r") {
		return strconv.Quote(s)
	}
	return "`" + s + "`"
}

func render(opts Options, tools []tool) ([]byte, error) {
	var b bytes.Buffer
	w := func(format string, a ...any) { fmt.Fprintf(&b, format, a...) }

	qual, fn := "", "generatedTools"
	if opts.RuntimeImport != "" {
		qual, fn = "mcp.", "Tools"
	}
	w("// Code generated by mcpgen. DO NOT EDIT.\n\n")
	w("package %s\n\n", opts.Package)
	if opts.RuntimeImport != "" {
		w("import %q\n\n", opts.RuntimeImport)
	}
	w("// %s lists one tool per API operation not marked %q.\n", fn, extension+": false")
	w("// A call is sent through the API pipeline as the operation's HTTP request.\n")
	w("func %s() []%sTool {\n\treturn []%sTool{\n", fn, qual, qual)
	for _, t := range tools {
		w("\t\t{\n")
		w("\t\t\tName:        %s,\n", strconv.Quote(t.name))
		w("\t\t\tOperationID: %s,\n", strconv.Quote(t.operationID))
		w("\t\t\tDescription: %s,\n", goString(t.description))
		w("\t\t\tInputSchema: %s,\n", goString(t.inputSchema))
		if t.readOnly {
			w("\t\t\tReadOnly:    true,\n")
		}
		w("\t\t\tMethod:      %s,\n", strconv.Quote(t.method))
		w("\t\t\tPath:        %s,\n", strconv.Quote(t.path))
		if len(t.pathParams) > 0 {
			w("\t\t\tPathParams:  %s,\n", goStrings(t.pathParams))
		}
		if len(t.queryParams) > 0 {
			w("\t\t\tQueryParams: %s,\n", goStrings(t.queryParams))
		}
		if t.body {
			w("\t\t\tBody:        true,\n")
		}
		w("\t\t},\n")
	}
	w("\t}\n}\n")

	src, err := format.Source(b.Bytes())
	if err != nil {
		return nil, fmt.Errorf("format generated code: %w\n%s", err, b.String())
	}
	return src, nil
}

func goStrings(list []string) string {
	quoted := make([]string, len(list))
	for i, s := range list {
		quoted[i] = strconv.Quote(s)
	}
	return "[]string{" + strings.Join(quoted, ", ") + "}"
}
