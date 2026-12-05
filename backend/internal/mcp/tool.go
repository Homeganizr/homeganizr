package mcp

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// generatedTool is one entry of the generated tool list (tools_gen.go).
type generatedTool struct {
	name        string
	description string
	inputSchema string // JSON Schema for the arguments object
	readOnly    bool   // the operation changes nothing
	call        func(ctx context.Context, api gen.StrictServerInterface, args json.RawMessage) (apiResult, error)
}

// apiResult is what the HTTP route would have written: a status and a JSON body.
type apiResult struct {
	status int
	body   []byte
}

var errNoResponse = errors.New("operation returned no response")

// decodeArguments fills the generated request object (or its Params) from the
// tool arguments. Fields are matched on their JSON names; unrelated keys are ignored.
func decodeArguments(args json.RawMessage, dst any) error {
	return json.Unmarshal(args, dst)
}

// capture runs a generated response visitor against an in-memory writer.
func capture(visit func(http.ResponseWriter) error) (apiResult, error) {
	w := &bufferedWriter{header: http.Header{}}
	if err := visit(w); err != nil {
		return apiResult{}, err
	}
	status := w.status
	if status == 0 {
		status = http.StatusOK
	}
	return apiResult{status: status, body: bytes.TrimSpace(w.body.Bytes())}, nil
}

type bufferedWriter struct {
	header http.Header
	status int
	body   bytes.Buffer
}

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
