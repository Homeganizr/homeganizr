package main

import (
	"bytes"
	"fmt"
	"go/format"
	"mime"
	"net/http"
	"regexp"
	"slices"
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
	// groupExtension names the group an operation offered to agents is shown
	// in (reading, tasks, ...); groupsExtension, at the document's root,
	// lists the groups in their order. readOnlyExtension marks an operation
	// that is not a GET but changes nothing (a preview).
	groupExtension    = "x-mcp-group"
	groupsExtension   = "x-mcp-groups"
	readOnlyExtension = "x-mcp-read-only"
	// maxBodyExtension marks an operation that takes a file, and says how many
	// bytes it may have; toolBytesExtension says how many an agent may send.
	maxBodyExtension   = "x-max-body-bytes"
	toolBytesExtension = "x-mcp-max-bytes"
	jsonType           = "application/json"
	fileType           = "application/octet-stream"
	maxName            = 64 // MCP tool names are limited to 64 characters
	// maxToolBytes is the most an agent may send as a file: in base64 it takes
	// 1,000,000 characters, which leaves room for the rest of the call in the
	// 1 MiB a request to /mcp has by default (http.max-body-bytes).
	maxToolBytes = 750_000
)

var operationIDPattern = regexp.MustCompile(`^[a-z][a-zA-Z0-9]*$`)

type tool struct {
	name        string // snake_case tool name
	operationID string
	description string
	inputSchema string
	readOnly    bool // GET and HEAD operations, and those marked x-mcp-read-only, change nothing
	destructive bool // DELETE operations
	// public reports an operation the contract does not secure: its tool is
	// always available, whoever calls, and has no group.
	public      bool
	group       string // the x-mcp-group of a tool that needs a member
	method      string
	path        string // the contract's path template
	pathParams  []string
	queryParams []string
	body        bool
	// fileBytes is how large the file an agent sends may be; 0 for a tool that
	// takes none. The body argument then holds the file in base64.
	fileBytes int64
}

// Generate reads the OpenAPI document at specPath and returns the source of
// the generated tools file. It fails, naming the operation, on anything it
// cannot represent faithfully.
func Generate(specPath string, opts Options) ([]byte, error) {
	tools, _, err := collect(specPath)
	if err != nil {
		return nil, err
	}
	return render(opts, tools)
}

// GenerateCatalog reads the OpenAPI document at specPath and returns the
// source of the tool catalogue file, in package pkg: every tool that needs a
// member, with its group and whether it changes something, by group in the
// order of the document's x-mcp-groups and by name within a group, and the
// names of the public tools. The household's limits and a token's tools are
// chosen from it.
func GenerateCatalog(specPath, pkg string) ([]byte, error) {
	tools, groups, err := collect(specPath)
	if err != nil {
		return nil, err
	}
	return renderCatalog(pkg, tools, groups)
}

// collect reads the document and builds one tool per operation offered to
// agents, sorted by name, and the document's groups.
func collect(specPath string) ([]tool, []string, error) {
	loader := openapi3.NewLoader()
	doc, err := loader.LoadFromFile(specPath)
	if err != nil {
		return nil, nil, fmt.Errorf("load %s: %w", specPath, err)
	}
	var comps openapi3.Schemas
	if doc.Components != nil {
		comps = doc.Components.Schemas
	}
	groups, err := documentGroups(doc)
	if err != nil {
		return nil, nil, err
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
				return nil, nil, fmt.Errorf("%s: %w", where, err)
			}
			skip, err := optedOut(op)
			if err != nil {
				return nil, nil, fmt.Errorf("%s: %w", where, err)
			}
			if skip {
				continue
			}
			t, err := buildTool(method, p, op, item.Parameters, comps)
			if err != nil {
				return nil, nil, fmt.Errorf("%s: %w", where, err)
			}
			if err := classify(&t, doc, op, groups); err != nil {
				return nil, nil, fmt.Errorf("%s: %w", where, err)
			}
			if other := shadowedBy(method, p, paths); other != "" {
				return nil, nil, fmt.Errorf("%s: a path argument could reach %s %s instead (the router prefers static segments): rename one of the paths, or mark this operation \"%s: false\"", where, method, other, extension)
			}
			if prev, dup := byName[t.name]; dup {
				return nil, nil, fmt.Errorf("%s: tool name %q is already used by %s", where, t.name, prev)
			}
			byName[t.name] = where
			tools = append(tools, t)
		}
	}
	sort.Slice(tools, func(i, j int) bool { return tools[i].name < tools[j].name })
	return tools, groups, nil
}

var groupPattern = regexp.MustCompile(`^[a-z][a-z_]*$`)

// documentGroups returns the document's x-mcp-groups, in order: none when it
// has no such list.
func documentGroups(doc *openapi3.T) ([]string, error) {
	v, ok := doc.Extensions[groupsExtension]
	if !ok {
		return nil, nil
	}
	list, ok := v.([]any)
	if !ok {
		return nil, fmt.Errorf("%s must be a list of group names, got %v", groupsExtension, v)
	}
	groups := make([]string, 0, len(list))
	seen := map[string]bool{}
	for _, g := range list {
		name, ok := g.(string)
		if !ok || !groupPattern.MatchString(name) {
			return nil, fmt.Errorf("%s: %v is not a group name (lower-case letters and _)", groupsExtension, g)
		}
		if seen[name] {
			return nil, fmt.Errorf("%s: %q is listed twice", groupsExtension, name)
		}
		seen[name] = true
		groups = append(groups, name)
	}
	return groups, nil
}

// classify sets what the household's limits and a token's scope need to
// know about a tool: whether it is public (the contract does not secure the
// operation), and otherwise its group (x-mcp-group, one of the document's
// x-mcp-groups); whether it changes something (any method but GET and HEAD,
// unless marked x-mcp-read-only); and whether it is destructive (DELETE).
func classify(t *tool, doc *openapi3.T, op *openapi3.Operation, groups []string) error {
	reqs := doc.Security
	if op.Security != nil {
		reqs = *op.Security
	}
	t.public = len(reqs) == 0
	if v, ok := op.Extensions[readOnlyExtension]; ok {
		b, isBool := v.(bool)
		switch {
		case !isBool:
			return fmt.Errorf("%s must be true or false, got %v", readOnlyExtension, v)
		case !b && t.readOnly:
			return fmt.Errorf("%s: false on a %s: such an operation is a read", readOnlyExtension, t.method)
		case b && t.method == http.MethodDelete:
			return fmt.Errorf("%s: true on a DELETE: a delete changes something", readOnlyExtension)
		}
		t.readOnly = t.readOnly || b
	}
	t.destructive = t.method == http.MethodDelete
	v, hasGroup := op.Extensions[groupExtension]
	if t.public {
		if hasGroup {
			return fmt.Errorf("%s on a public operation: its tool is always available and is not one a household or a token chooses", groupExtension)
		}
		return nil
	}
	if !hasGroup {
		return fmt.Errorf("no %s: every operation offered to agents names the group it is shown in (one of %s), or is marked \"%s: false\"", groupExtension, groupsExtension, extension)
	}
	g, ok := v.(string)
	if !ok || !slices.Contains(groups, g) {
		return fmt.Errorf("%s %v is not one of the document's %s %v", groupExtension, v, groupsExtension, groups)
	}
	t.group = g
	return nil
}

// checkBodyTypes refuses a request body that is not JSON, for every
// operation, opted out of MCP or not, with one exception: an operation marked
// with x-max-body-bytes takes a file (application/octet-stream) and nothing
// else, which the handler reads itself. The pipeline reads a JSON body once,
// strictly, and the handler receives that validated value; a form or
// multipart body would be read a second time by the generated handler, which
// merges in the query string and so skips the contract's rules. The pipeline
// refuses such bodies with 415, so a contract that declares one could never
// be served.
func checkBodyTypes(op *openapi3.Operation) error {
	limit, isFile, err := byteLimit(op, maxBodyExtension)
	if err != nil {
		return err
	}
	if op.RequestBody == nil || op.RequestBody.Value == nil {
		if isFile {
			return fmt.Errorf("%s: %d on an operation without a request body", maxBodyExtension, limit)
		}
		return nil
	}
	if isFile {
		content := op.RequestBody.Value.Content
		if len(content) != 1 || content[fileType] == nil || !op.RequestBody.Value.Required {
			return fmt.Errorf("%s is for an operation that takes a file: its request body must be required and have the content type %s only", maxBodyExtension, fileType)
		}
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

// byteLimit reads an extension that holds a number of bytes, and says whether
// the operation has it.
func byteLimit(op *openapi3.Operation, name string) (int64, bool, error) {
	v, ok := op.Extensions[name]
	if !ok {
		return 0, false, nil
	}
	n, ok := v.(float64)
	if !ok || n < 1 || n != float64(int64(n)) {
		return 0, false, fmt.Errorf("%s must be a whole number of bytes, got %v", name, v)
	}
	return int64(n), true, nil
}

// fileArgument is the schema of the body argument of a tool that takes a file.
func fileArgument(op *openapi3.Operation) (map[string]any, int64, error) {
	most, _, err := byteLimit(op, maxBodyExtension)
	if err != nil {
		return nil, 0, err
	}
	limit, ok, err := byteLimit(op, toolBytesExtension)
	switch {
	case err != nil:
		return nil, 0, err
	case !ok:
		return nil, 0, fmt.Errorf("an operation that takes a file says with %s how large the one an agent sends may be, or is marked \"%s: false\"", toolBytesExtension, extension)
	case limit > most || limit > maxToolBytes:
		return nil, 0, fmt.Errorf("%s: %d is more than %s (%d) or than a call can carry (%d)", toolBytesExtension, limit, maxBodyExtension, most, int64(maxToolBytes))
	}
	return map[string]any{
		"type":            "string",
		"contentEncoding": "base64",
		"minLength":       1,
		"maxLength":       (limit + 2) / 3 * 4,
		"description": fmt.Sprintf("The bytes of the file, in base64 (the standard alphabet, padded). "+
			"The file has at most %d bytes: make a larger one smaller first.", limit),
	}, limit, nil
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

	if _, isFile := op.Extensions[maxBodyExtension]; isFile {
		argument, limit, err := fileArgument(op)
		if err != nil {
			return tool{}, err
		}
		props["body"] = argument
		required = append(required, "body")
		t.body, t.fileBytes = true, limit
		t.description += fmt.Sprintf("\n\nAn agent can send a file of at most %d bytes.", limit)
	} else if rb := op.RequestBody; rb != nil && rb.Value != nil {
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
		if t.destructive {
			w("\t\t\tDestructive: true,\n")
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
		if t.fileBytes > 0 {
			w("\t\t\tFileBytes:   %d,\n", t.fileBytes)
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

// renderCatalog writes the catalogue file: the groups in order, the tools
// that need a member, by group and then by name, and the public tools.
func renderCatalog(pkg string, tools []tool, groups []string) ([]byte, error) {
	order := map[string]int{}
	for i, g := range groups {
		order[g] = i
	}
	var member []tool
	var public []string
	for _, t := range tools {
		if t.public {
			public = append(public, t.name)
			continue
		}
		member = append(member, t)
	}
	// tools is sorted by name already: a stable sort keeps that within a group.
	sort.SliceStable(member, func(i, j int) bool { return order[member[i].group] < order[member[j].group] })

	var b bytes.Buffer
	w := func(format string, a ...any) { fmt.Fprintf(&b, format, a...) }
	w("// Code generated by mcpgen. DO NOT EDIT.\n\n")
	w("package %s\n\n", pkg)
	w("// generatedGroups are the contract's %s, in order.\n", groupsExtension)
	w("func generatedGroups() []Group {\n\treturn []Group{")
	for i, g := range groups {
		if i > 0 {
			w(", ")
		}
		w("%q", g)
	}
	w("}\n}\n\n")
	w("// generatedTools are the tools that need a member, by group and by name.\n")
	w("func generatedTools() []Tool {\n\treturn []Tool{\n")
	for _, t := range member {
		w("\t\t{Name: %q, Group: %q, ReadOnly: %t},\n", t.name, t.group, t.readOnly)
	}
	w("\t}\n}\n\n")
	w("// generatedPublic are the tools of operations the contract does not secure.\n")
	w("func generatedPublic() []string {\n\treturn []string{")
	for i, name := range public {
		if i > 0 {
			w(", ")
		}
		w("%q", name)
	}
	w("}\n}\n")
	src, err := format.Source(b.Bytes())
	if err != nil {
		return nil, fmt.Errorf("format generated catalogue: %w\n%s", err, b.String())
	}
	return src, nil
}
