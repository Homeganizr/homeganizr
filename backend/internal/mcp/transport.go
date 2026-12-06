package mcp

import (
	"bufio"
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"strings"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// writeErrorResponse answers with the API's standard Error shape.
func writeErrorResponse(w http.ResponseWriter, status int, code, message string) {
	h := w.Header()
	h.Del("Content-Length")
	h.Del("X-Content-Type-Options")
	h.Set("Content-Type", "application/json")
	w.WriteHeader(status)
	// Encoding a struct of two strings cannot fail; a write error means the
	// client is gone, and the refusal is already logged.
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
			// Unreading the byte just read cannot fail.
			_ = br.UnreadByte()
			if c == '[' {
				ctx := r.Context()
				observability.Refused(ctx, http.StatusBadRequest, "batch", "", i18n.Render(i18n.English, i18n.ErrorInvalidRequestBatch, nil))
				writeErrorResponse(w, http.StatusBadRequest, "invalid_request", i18n.RenderContext(ctx, i18n.ErrorInvalidRequestBatch, nil))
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
			// msg["error"] was just decoded as an object above, and
			// re-encoding decoded JSON values cannot fail.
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
	// A failed write means the client is gone; the request line records the status.
	_, _ = w.ResponseWriter.Write(out)
}

// sdkMessages are the SDK's transport refusals that quote nothing from the
// request, with the catalogue message each is answered with, in the
// request's language. Any other refusal gets a fixed message for its status,
// since some SDK messages quote the request (the malformed payload, the Host
// header).
var sdkMessages = map[string]i18n.MessageID{
	"Method Not Allowed":                      i18n.ErrorMethodNotAllowedPath,
	"Content-Type must be 'application/json'": i18n.ErrorUnsupportedMediaTypeNoJSON,
	"POST requires a non-empty body":          i18n.ErrorContractBodyRequired,
	"session not found":                       i18n.ErrorNotFoundSession,
	"Accept must contain both 'application/json' and 'text/event-stream'": i18n.ErrorInvalidRequestMCPAccept,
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
		code, message, rule := "invalid_request", i18n.ErrorInvalidRequestNotMCP, "mcp_transport"
		switch {
		case ew.status >= http.StatusInternalServerError:
			code, message = "internal", i18n.ErrorInternalUnexpected
		case ew.status == http.StatusNotFound:
			code, message, rule = "not_found", i18n.ErrorNotFoundSession, "session_not_found"
		case ew.status == http.StatusMethodNotAllowed:
			code, message, rule = "method_not_allowed", i18n.ErrorMethodNotAllowedPath, observability.RuleMethodNotAllowed
		case ew.status == http.StatusRequestEntityTooLarge:
			code, message, rule = "payload_too_large", i18n.ErrorPayloadTooLargeBody, observability.RuleBodyTooLarge
		case ew.status == http.StatusUnsupportedMediaType:
			code, rule = "unsupported_media_type", observability.RuleContentType
		case ew.status == http.StatusForbidden:
			code, message, rule = "forbidden", i18n.ErrorForbiddenRefused, "forbidden"
		}
		// The reason logged is English: the SDK's own fixed text when it is
		// one of them, otherwise the English text of the answer.
		reason := ""
		if id, ok := sdkMessages[text]; ok && ew.status < http.StatusInternalServerError {
			message, reason = id, text
		}
		if reason == "" {
			reason = i18n.Render(i18n.English, message, nil)
		}
		if ew.status >= http.StatusInternalServerError {
			// The SDK logs the failure itself, at Error, through this
			// server's logger ("failed to connect", with the cause), and that
			// line cannot be turned off: this one is Debug, so the failure is
			// logged at Error once. The request line records the 500.
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "mcp transport failed",
				slog.Int(observability.KeyStatus, ew.status))
		} else {
			// Only the SDK's fixed messages are logged: the others can quote
			// the request.
			observability.Refused(ctx, ew.status, rule, "", reason)
		}
		writeErrorResponse(w, ew.status, code, i18n.RenderContext(ctx, message, nil))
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
