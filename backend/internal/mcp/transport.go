package mcp

import (
	"bufio"
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"strconv"
	"strings"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// writeErrorResponse answers with the API's standard Error shape.
func writeErrorResponse(w http.ResponseWriter, status int, code, message string) {
	h := w.Header()
	h.Del("Content-Length")
	h.Del("X-Content-Type-Options")
	h.Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(gen.Error{Code: code, Message: message})
}

// refuseBatches answers a JSON-RPC batch (a POST body whose first value is
// an array) with 400, before the SDK reads it. Current MCP protocol versions
// have no batches, and the SDK accepts them from older clients: thousands of
// tool calls, each a full pipeline run, in one HTTP request that a rate
// limit at the edge would count once.
func refuseBatches(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.Body == nil || r.Body == http.NoBody {
			next.ServeHTTP(w, r)
			return
		}
		br := bufio.NewReader(r.Body)
		for {
			c, err := br.ReadByte()
			if err != nil {
				break // the SDK reads the same error again from br
			}
			if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
				continue // white space before a JSON value means nothing
			}
			_ = br.UnreadByte()
			if c == '[' {
				ctx := r.Context()
				observability.Logger(ctx).WarnContext(ctx, "mcp request refused", "reason", "batch")
				writeErrorResponse(w, http.StatusBadRequest, "invalid_request", "JSON-RPC batches are not supported: send one message per request")
				return
			}
			break
		}
		r.Body = struct {
			io.Reader
			io.Closer
		}{br, r.Body}
		next.ServeHTTP(w, r)
	})
}

// rpcMessages are the messages JSON-RPC errors are answered with, by code.
// The SDK's own messages quote the request (the params it could not read, the
// name of the tool it does not know), so none of them is sent.
var rpcMessages = map[int]string{
	-32700: "parse error",
	-32600: "invalid request",
	-32601: "method not found",
	-32602: "invalid params",
	-32603: "internal error",
}

// fixedRPCErrors replaces the message of every JSON-RPC error the SDK
// answers with a fixed text for its code, keeping the code, the id and any
// data. Answers that are not JSON, and JSON answers that are not errors (tool
// results, whose isError content is this package's own), pass through
// unchanged.
func fixedRPCErrors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rw := &rpcWriter{ResponseWriter: w}
		next.ServeHTTP(rw, r)
		rw.finish()
	})
}

type rpcWriter struct {
	http.ResponseWriter
	held   bool // a JSON answer is buffered in body
	status int
	body   bytes.Buffer
}

func (w *rpcWriter) WriteHeader(status int) {
	if w.status != 0 {
		return
	}
	w.status = status
	if status == http.StatusOK && strings.HasPrefix(w.Header().Get("Content-Type"), "application/json") {
		w.held = true
		return
	}
	w.ResponseWriter.WriteHeader(status)
}

func (w *rpcWriter) Write(p []byte) (int, error) {
	if w.status == 0 {
		w.WriteHeader(http.StatusOK)
	}
	if w.held {
		return w.body.Write(p)
	}
	return w.ResponseWriter.Write(p)
}

func (w *rpcWriter) Flush() {
	if w.held {
		return
	}
	if f, ok := w.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (w *rpcWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }

func (w *rpcWriter) finish() {
	if !w.held {
		return
	}
	out := w.body.Bytes()
	if bytes.Contains(out, []byte(`"error"`)) {
		var msg map[string]json.RawMessage
		var rpcErr struct {
			Code int `json:"code"`
		}
		if json.Unmarshal(out, &msg) == nil && msg["error"] != nil && json.Unmarshal(msg["error"], &rpcErr) == nil {
			var full map[string]json.RawMessage
			_ = json.Unmarshal(msg["error"], &full)
			text, ok := rpcMessages[rpcErr.Code]
			if !ok {
				text = "error"
			}
			full["message"], _ = json.Marshal(text)
			msg["error"], _ = json.Marshal(full)
			if b, err := json.Marshal(msg); err == nil {
				out = b
			}
		}
	}
	h := w.Header()
	h.Del("Content-Length")
	h.Set("Content-Length", strconv.Itoa(len(out)))
	w.ResponseWriter.WriteHeader(w.status)
	_, _ = w.ResponseWriter.Write(out)
}

// sdkMessages are the SDK's transport refusals that quote nothing from the
// request: they are passed on as the message. Any other refusal gets a fixed
// message for its status, since some SDK messages quote the request (the
// malformed payload, the Host header).
var sdkMessages = map[string]bool{
	"Method Not Allowed":                      true,
	"Content-Type must be 'application/json'": true,
	"POST requires a non-empty body":          true,
	"session not found":                       true,
	"Accept must contain both 'application/json' and 'text/event-stream'": true,
}

// standardErrors turns the SDK's plain-text transport refusals (405, 415,
// a malformed message) into the standard Error shape. JSON-RPC answers, errors
// included, are untouched.
func standardErrors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ew := &errorWriter{ResponseWriter: w}
		next.ServeHTTP(ew, r)
		if ew.status == 0 {
			return
		}
		text := strings.TrimSpace(ew.body.String())
		ctx := r.Context()
		observability.Logger(ctx).DebugContext(ctx, "mcp transport refused the request", "status", ew.status, "error", text)
		code, message := "invalid_request", "the request is not a valid MCP request"
		switch {
		case ew.status >= http.StatusInternalServerError:
			code, message = "internal", "internal error"
		case ew.status == http.StatusNotFound:
			code, message = "not_found", "session not found"
		case ew.status == http.StatusMethodNotAllowed:
			code, message = "method_not_allowed", "this method is not allowed on this path"
		case ew.status == http.StatusRequestEntityTooLarge:
			code, message = "payload_too_large", "the request body is too large"
		case ew.status == http.StatusUnsupportedMediaType:
			code = "unsupported_media_type"
		case ew.status == http.StatusForbidden:
			code, message = "forbidden", "the request was refused"
		}
		if sdkMessages[text] && ew.status < http.StatusInternalServerError {
			message = text
		}
		writeErrorResponse(w, ew.status, code, message)
	})
}

// errorWriter holds back a non-JSON error answer so that standardErrors can
// replace it; everything else goes straight through.
type errorWriter struct {
	http.ResponseWriter
	status int // set when the answer is held back
	body   bytes.Buffer
	sent   bool
}

func (w *errorWriter) WriteHeader(status int) {
	if w.sent || w.status != 0 {
		return
	}
	if status >= http.StatusBadRequest && !strings.HasPrefix(w.Header().Get("Content-Type"), "application/json") {
		w.status = status
		return
	}
	w.sent = true
	w.ResponseWriter.WriteHeader(status)
}

func (w *errorWriter) Write(p []byte) (int, error) {
	if !w.sent && w.status == 0 {
		w.WriteHeader(http.StatusOK)
	}
	if w.status != 0 {
		return w.body.Write(p)
	}
	return w.ResponseWriter.Write(p)
}

func (w *errorWriter) Flush() {
	if w.status != 0 {
		return
	}
	w.sent = true // a flush sends the header
	if f, ok := w.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (w *errorWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }
