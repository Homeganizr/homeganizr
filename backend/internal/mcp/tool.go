package mcp

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/go-chi/chi/v5"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// Tool is one API operation as an MCP tool. The generated tools file
// (tools_gen.go, by tools/mcpgen) lists one per operation of the contract.
//
// A tool holds no logic of its own: a call is turned into the HTTP request
// for its operation and sent through the API pipeline, so MCP accepts exactly
// what HTTP accepts and runs exactly the same checks.
type Tool struct {
	Name string
	// OperationID is the contract's operationId. The request a call builds
	// is marked with it, and the pipeline refuses the call if that request
	// routes to any other operation.
	OperationID string
	Description string
	// InputSchema is the JSON Schema of the arguments object, published to
	// agents. It describes the request; the pipeline is what enforces it.
	InputSchema string
	// ReadOnly marks operations that change nothing: GET and HEAD, and
	// those the contract marks x-mcp-read-only (a preview).
	ReadOnly bool
	// Destructive marks operations that remove something (DELETE).
	Destructive bool
	// Method and Path are the operation's, Path as the contract's template
	// ("/api/v1/tasks/{taskId}").
	Method string
	Path   string
	// PathParams and QueryParams are the parameter names, which are also the
	// argument names. The request body, if any, is the "body" argument.
	PathParams  []string
	QueryParams []string
	Body        bool
	// FileBytes is set for an operation that takes a file: the "body" argument
	// is then the file in base64, of at most this many bytes, and the request
	// carries the bytes themselves.
	FileBytes int
}

// argumentError means the arguments cannot be turned into a request at all
// (not an object, an unknown name, an object where a parameter needs a
// value). Everything else is the pipeline's to judge. It is rendered in the
// call's language when answered; Error is the English text, for logs.
type argumentError struct {
	id   i18n.MessageID
	data i18n.Data
}

func (e *argumentError) Error() string { return i18n.Render(i18n.English, e.id, e.data) }

func argError(id i18n.MessageID, data i18n.Data) error { return &argumentError{id, data} }

// request builds the HTTP request for a call. It carries ctx, and with it
// everything the transport put there (request id, logger, and later the
// authenticated member and the household), and nothing else from the MCP
// request: no headers, so nothing is authenticated twice.
func (t Tool) request(ctx context.Context, raw json.RawMessage) (*http.Request, error) {
	args := map[string]json.RawMessage{}
	if len(bytes.TrimSpace(raw)) > 0 {
		if err := json.Unmarshal(raw, &args); err != nil || args == nil {
			return nil, argError(i18n.ErrorInvalidArgumentsNotObject, nil)
		}
	}
	known := map[string]bool{}
	for _, p := range t.PathParams {
		known[p] = true
	}
	for _, p := range t.QueryParams {
		known[p] = true
	}
	if t.Body {
		known["body"] = true
	}
	for k := range args {
		// Exact names only: a differently cased key is not an argument.
		if !known[k] {
			return nil, argError(i18n.ErrorInvalidArgumentsUnknownName, nil)
		}
	}

	path := t.Path
	for _, p := range t.PathParams {
		v, ok, err := scalar(args[p])
		if err != nil {
			return nil, argError(i18n.ErrorInvalidArgumentsNotScalar, i18n.Data{"Name": p})
		}
		if !ok {
			return nil, argError(i18n.ErrorInvalidArgumentsRequired, i18n.Data{"Name": p})
		}
		if v == "" {
			// An empty segment would make another path ("/things/" for
			// "/things/{thingId}").
			return nil, argError(i18n.ErrorInvalidArgumentsEmpty, i18n.Data{"Name": p})
		}
		// Escaped, "/" included, so a value stays one path segment. "." and
		// ".." stay as they are: neither router cleans dot segments, and the
		// pipeline refuses a request that routes to another operation.
		path = strings.ReplaceAll(path, "{"+p+"}", url.PathEscape(v))
	}

	query := url.Values{}
	for _, p := range t.QueryParams {
		raw, present := args[p]
		if !present {
			continue
		}
		var list []json.RawMessage
		if json.Unmarshal(raw, &list) == nil && list != nil {
			for _, item := range list {
				v, ok, err := scalar(item)
				if err != nil || !ok {
					return nil, argError(i18n.ErrorInvalidArgumentsListItems, i18n.Data{"Name": p})
				}
				query.Add(p, v)
			}
			continue
		}
		v, ok, err := scalar(raw)
		if err != nil {
			return nil, argError(i18n.ErrorInvalidArgumentsNotScalarOrList, i18n.Data{"Name": p})
		}
		if ok {
			query.Add(p, v)
		}
	}
	target := path
	if len(query) > 0 {
		target += "?" + query.Encode()
	}

	var body io.Reader = http.NoBody
	b, hasBody := args["body"]
	hasBody = hasBody && !bytes.Equal(bytes.TrimSpace(b), []byte("null"))
	contentType := "application/json"
	if t.FileBytes > 0 {
		file, err := fileFrom(b, hasBody, t.FileBytes)
		if err != nil {
			return nil, err
		}
		b, hasBody, contentType = file, true, "application/octet-stream"
	}
	if hasBody {
		// Sent as given, byte for byte, so the pipeline sees what an HTTP
		// client would have sent.
		body = bytes.NewReader(b)
	}

	// The MCP request's chi routing state must not leak into the pipeline's
	// router: it would route on it and rewrite the MCP request's route label.
	ctx = context.WithValue(ctx, chi.RouteCtxKey, (*chi.Context)(nil))
	ctx = api.WithOperation(ctx, t.OperationID)
	req, err := http.NewRequestWithContext(ctx, t.Method, target, body)
	if err != nil {
		return nil, fmt.Errorf("tool %s: build request: %w", t.Name, err)
	}
	if hasBody {
		req.Header.Set("Content-Type", contentType)
	}
	return req, nil
}

// fileFrom reads the file of a tool that takes one: base64, standard and
// padded, as the tool's schema says.
func fileFrom(argument json.RawMessage, given bool, limit int) ([]byte, error) {
	if !given {
		return nil, argError(i18n.ErrorInvalidArgumentsRequired, i18n.Data{"Name": "body"})
	}
	var text string
	if err := json.Unmarshal(argument, &text); err != nil {
		return nil, argError(i18n.ErrorInvalidArgumentsNotBase64, i18n.Data{"Name": "body"})
	}
	if text == "" {
		return nil, argError(i18n.ErrorInvalidArgumentsEmpty, i18n.Data{"Name": "body"})
	}
	if base64.StdEncoding.DecodedLen(len(text)) > limit+2 {
		return nil, argError(i18n.ErrorInvalidArgumentsFileTooLarge, i18n.Data{"Name": "body", "Bytes": limit})
	}
	file, err := base64.StdEncoding.DecodeString(text)
	if err != nil {
		return nil, argError(i18n.ErrorInvalidArgumentsNotBase64, i18n.Data{"Name": "body"})
	}
	if len(file) > limit {
		return nil, argError(i18n.ErrorInvalidArgumentsFileTooLarge, i18n.Data{"Name": "body", "Bytes": limit})
	}
	return file, nil
}

// scalar turns a JSON string, number or boolean into its query or path form.
// Numbers keep their exact text, so 5.0 stays 5.0 and the pipeline refuses it
// for an integer as it would over HTTP. Absent and null are not present.
func scalar(raw json.RawMessage) (string, bool, error) {
	if len(raw) == 0 {
		return "", false, nil
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		return "", false, err
	}
	switch x := v.(type) {
	case nil:
		return "", false, nil
	case string:
		return x, true, nil
	case json.Number:
		return x.String(), true, nil
	case bool:
		return strconv.FormatBool(x), true, nil
	}
	return "", false, errors.New("not a scalar")
}

// bufferedWriter records what the pipeline answers.
type bufferedWriter struct {
	header http.Header
	status int
	body   bytes.Buffer
}

func newBufferedWriter() *bufferedWriter { return &bufferedWriter{header: http.Header{}} }

func (w *bufferedWriter) Header() http.Header { return w.header }

func (w *bufferedWriter) WriteHeader(status int) {
	if w.status == 0 {
		w.status = status
	}
}

func (w *bufferedWriter) Write(p []byte) (int, error) {
	if w.status == 0 {
		w.status = http.StatusOK
	}
	return w.body.Write(p)
}

// result returns the status (200 if nothing was written) and the trimmed body.
func (w *bufferedWriter) result() (int, []byte) {
	status := w.status
	if status == 0 {
		status = http.StatusOK
	}
	return status, bytes.TrimSpace(w.body.Bytes())
}
