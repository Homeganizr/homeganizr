package main

import (
	"bytes"
	"fmt"
	"go/format"
	"net/http"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"github.com/getkin/kin-openapi/openapi3"
)

// Options configures the generated file.
type Options struct {
	Package   string // package clause of the generated file
	GenImport string // import path of the oapi-codegen package
}

const (
	extension = "x-mcp"
	jsonType  = "application/json"
	maxName   = 64 // MCP tool names are limited to 64 characters
)

var operationIDPattern = regexp.MustCompile(`^[a-z][a-zA-Z0-9]*$`)

type tool struct {
	name        string // snake_case tool name
	goName      string // oapi-codegen operation name, e.g. GetHealth
	description string
	inputSchema string
	hasParams   bool // the request object has a Params field (query parameters)
	readOnly    bool // GET and HEAD operations change nothing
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
			skip, err := optedOut(op)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", where, err)
			}
			if skip {
				continue
			}
			t, err := buildTool(method, op, item.Parameters, comps)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", where, err)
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

func buildTool(method string, op *openapi3.Operation, pathParams openapi3.Parameters, comps openapi3.Schemas) (tool, error) {
	if op.OperationID == "" {
		return tool{}, fmt.Errorf("missing operationId (add one, or mark the operation \"%s: false\")", extension)
	}
	if !operationIDPattern.MatchString(op.OperationID) {
		return tool{}, fmt.Errorf("operationId %q must be lowerCamelCase letters and digits", op.OperationID)
	}
	t := tool{
		name:     snakeCase(op.OperationID),
		goName:   strings.ToUpper(op.OperationID[:1]) + op.OperationID[1:],
		readOnly: method == http.MethodGet || method == http.MethodHead,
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
		if lower == "body" || lower == "params" {
			return tool{}, fmt.Errorf("parameter name %q is reserved by the generated tool input (\"body\" holds the request body)", pv.Name)
		}
		if other, dup := seen[lower]; dup {
			return tool{}, fmt.Errorf("parameters %q and %q clash (names are matched case-insensitively)", other, pv.Name)
		}
		seen[lower] = pv.Name
		if pv.Schema == nil {
			return tool{}, fmt.Errorf("parameter %q has no schema (content-based parameters are not supported)", pv.Name)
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
			t.hasParams = true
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

	w("// Code generated by mcpgen. DO NOT EDIT.\n\n")
	w("package %s\n\n", opts.Package)
	if len(tools) > 0 { // with no tools the imports would be unused
		w("import (\n\t\"context\"\n\t\"encoding/json\"\n\n\t%q\n)\n\n", opts.GenImport)
	}
	w("// generatedTools lists one tool per API operation not marked %q.\n", extension+": false")
	w("// Each tool calls the same strict-server method as the HTTP route.\n")
	w("func generatedTools() []generatedTool {\n\treturn []generatedTool{\n")
	for _, t := range tools {
		w("\t\t{\n")
		w("\t\t\tname:        %s,\n", strconv.Quote(t.name))
		w("\t\t\tdescription: %s,\n", goString(t.description))
		w("\t\t\tinputSchema: %s,\n", goString(t.inputSchema))
		if t.readOnly {
			w("\t\t\treadOnly:    true,\n")
		}
		w("\t\t\tcall: func(ctx context.Context, api gen.StrictServerInterface, args json.RawMessage) (apiResult, error) {\n")
		w("\t\t\t\tvar req gen.%sRequestObject\n", t.goName)
		w("\t\t\t\tif err := decodeArguments(args, &req); err != nil {\n\t\t\t\t\treturn apiResult{}, err\n\t\t\t\t}\n")
		if t.hasParams {
			w("\t\t\t\tif err := decodeArguments(args, &req.Params); err != nil {\n\t\t\t\t\treturn apiResult{}, err\n\t\t\t\t}\n")
		}
		w("\t\t\t\tresp, err := api.%s(ctx, req)\n", t.goName)
		w("\t\t\t\tif err != nil {\n\t\t\t\t\treturn apiResult{}, err\n\t\t\t\t}\n")
		w("\t\t\t\tif resp == nil {\n\t\t\t\t\treturn apiResult{}, errNoResponse\n\t\t\t\t}\n")
		w("\t\t\t\treturn capture(resp.Visit%sResponse)\n", t.goName)
		w("\t\t\t},\n")
		w("\t\t},\n")
	}
	w("\t}\n}\n")

	src, err := format.Source(b.Bytes())
	if err != nil {
		return nil, fmt.Errorf("format generated code: %w\n%s", err, b.String())
	}
	return src, nil
}
