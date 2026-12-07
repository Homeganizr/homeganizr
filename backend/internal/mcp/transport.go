package mcp

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/modelcontextprotocol/go-sdk/jsonrpc"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"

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

// refuseBatches keeps the dedicated batch refusal ahead of SDK negotiation.
func refuseBatches(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.Body == nil || r.Body == http.NoBody {
			next.ServeHTTP(w, r)
			return
		}
		// Bound the probe too: otherwise a whitespace-only body could be
		// drained here before the SDK gets a chance to enforce its limit.
		limitedBody := http.MaxBytesReader(w, r.Body, sdk.DefaultMaxRequestBodyBytes)
		body := &batchProbe{ReadCloser: limitedBody, reader: bufio.NewReader(limitedBody)}
		if body.isBatch() {
			ctx := r.Context()
			observability.Refused(ctx, http.StatusBadRequest, "batch", "", i18n.Render(i18n.English, i18n.ErrorInvalidRequestBatch, nil))
			writeErrorResponse(w, http.StatusBadRequest, "invalid_request", i18n.RenderContext(ctx, i18n.ErrorInvalidRequestBatch, nil))
			return
		}
		// The source is already bounded, including bytes buffered while probing.
		// The SDK decides when to read and maps MaxBytesError to 413.
		r.Body = body
		next.ServeHTTP(w, r)
	})
}

type batchProbe struct {
	io.ReadCloser
	reader  *bufio.Reader
	skipped int64
	err     error
}

func (b *batchProbe) isBatch() bool {
	for {
		c, err := b.reader.ReadByte()
		if err != nil {
			if err == io.EOF && b.skipped > 0 {
				// Preserve the distinction between a blank and an empty body.
				b.reader.Reset(strings.NewReader(" "))
				b.skipped--
			} else {
				b.err = err // replay read failures, including the body limit
			}
			return false
		}
		switch c {
		case ' ', '\t', '\n', '\r':
			b.skipped++
			continue
		case '[':
			return true
		}
		_ = b.reader.UnreadByte()
		return false
	}
}

func (b *batchProbe) Read(p []byte) (int, error) {
	if b.err != nil {
		return 0, b.err
	}
	return b.reader.Read(p)
}

// rpcBody checks the envelope when the stateless SDK reads the body, after
// it has accepted the HTTP headers. A local refusal stops SDK dispatch and
// standardErrors uses its recorded cause when the SDK reports the read error.
type rpcBody struct {
	io.ReadCloser
	reader *bytes.Reader
	code   int
	id     json.RawMessage
	method string
}

func (b *rpcBody) Read(p []byte) (int, error) {
	if b.reader == nil {
		data, err := b.readMessage()
		if err != nil {
			return 0, err
		}
		b.reader = bytes.NewReader(data)
	}
	return b.reader.Read(p)
}

func (b *rpcBody) readMessage() ([]byte, error) {
	data, err := io.ReadAll(b.ReadCloser)
	if err != nil || len(data) == 0 {
		return data, err // the SDK handles read errors and empty bodies
	}
	b.code = b.checkEnvelope(data)
	if b.code != 0 {
		return nil, fs.ErrInvalid
	}
	return data, nil
}

func (b *rpcBody) checkEnvelope(data []byte) int {
	if !utf8.Valid(data) {
		return jsonrpc.CodeParseError
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(data, &fields); err != nil {
		var syntax *json.SyntaxError
		if errors.As(err, &syntax) {
			return jsonrpc.CodeParseError
		}
		return jsonrpc.CodeInvalidRequest
	}

	id := fields["id"]
	if len(id) > 0 && (id[0] == '"' || id[0] == '-' || id[0] >= '0' && id[0] <= '9') {
		b.id = id
	}
	var version string
	if json.Unmarshal(fields["jsonrpc"], &version) != nil || version != "2.0" {
		return jsonrpc.CodeInvalidRequest
	}
	method, params := fields["method"], fields["params"]
	result, rpcError := fields["result"], fields["error"]
	if method == nil {
		// The streamable transport also accepts client responses.
		if b.id != nil && params == nil && (result != nil) != (rpcError != nil) {
			return 0
		}
		return jsonrpc.CodeInvalidRequest
	}
	if method[0] != '"' || result != nil || rpcError != nil || (id != nil && b.id == nil) {
		return jsonrpc.CodeInvalidRequest
	}
	if params != nil && params[0] != '{' && params[0] != '[' {
		return jsonrpc.CodeInvalidRequest
	}
	_ = json.Unmarshal(method, &b.method) // already validated as a JSON string
	return 0
}

// refusal recognizes the pinned SDK's plain-text single-message errors from
// reading, decoding, method lookup and request preflight.
func (b *rpcBody) refusal(text string) int {
	switch {
	case text == "failed to read body: "+fs.ErrInvalid.Error():
		return b.code
	case strings.HasPrefix(text, "malformed payload: "):
		return jsonrpc.CodeInvalidRequest
	case strings.HasPrefix(text, "invalid request: "):
		return jsonrpc.CodeInvalidRequest // SDK checkRequest wraps ErrInvalidRequest
	case b.id != nil && text == fmt.Sprintf("JSON RPC not handled: %q unsupported", b.method):
		return jsonrpc.CodeMethodNotFound // legacy SDK transport response
	default:
		return 0
	}
}

func writeRPCError(w http.ResponseWriter, status, code int, id json.RawMessage) {
	h := w.Header()
	h.Del("Content-Length")
	h.Del("X-Content-Type-Options")
	h.Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(struct {
		Version string          `json:"jsonrpc"`
		ID      json.RawMessage `json:"id"`
		Error   jsonrpc.Error   `json:"error"`
	}{Version: "2.0", ID: id, Error: jsonrpc.Error{Code: int64(code), Message: rpcMessages[code]}})
}

// rpcMessages are the messages JSON-RPC errors are answered with, by code.
// The SDK's own messages quote the request (the params it could not read, the
// name of the tool it does not know), so none of them is sent.
var rpcMessages = map[int]string{
	jsonrpc.CodeParseError:     "parse error",
	jsonrpc.CodeInvalidRequest: "invalid request",
	jsonrpc.CodeMethodNotFound: "method not found",
	jsonrpc.CodeInvalidParams:  "invalid params",
	jsonrpc.CodeInternalError:  "internal error",
}

// fixedRPCErrors replaces the message of every JSON-RPC error the SDK
// answers with a fixed text for its code, keeping the code, the id and any
// data. Answers that are not JSON, and JSON answers that are not errors (tool
// results, whose isError content is this package's own), pass through
// unchanged.
func fixedRPCErrors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := r.Body.(*rpcBody)
		rw := &rpcWriter{ResponseWriter: w, request: body}
		next.ServeHTTP(rw, r)
		rw.finish(r.Context())
	})
}

type rpcWriter struct {
	http.ResponseWriter
	request *rpcBody
	held    bool // a JSON answer is buffered in body
	status  int
	body    bytes.Buffer
}

func (w *rpcWriter) WriteHeader(status int) {
	if w.status != 0 {
		return
	}
	w.status = status
	if (status == http.StatusOK || status == http.StatusNotFound) && strings.HasPrefix(w.Header().Get("Content-Type"), "application/json") {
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

func (w *rpcWriter) finish(ctx context.Context) {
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
			if rpcErr.Code == jsonrpc.CodeMethodNotFound && w.request != nil && w.request.id != nil {
				msg["id"] = w.request.id
				// The SDK rejects this call before receiving middleware can log it.
				if w.status == http.StatusNotFound {
					observability.Refused(ctx, w.status, "mcp_transport", "", text)
				}
			}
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

// standardErrors turns the SDK's plain-text transport refusals (e.g. 405,
// 415) into the standard Error shape. Single-message protocol refusals get a
// JSON-RPC envelope. JSON-RPC answers from the SDK pass through.
func standardErrors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ew := &errorWriter{ResponseWriter: w}
		var body *rpcBody
		// The SDK checks Last-Event-ID after its first read of the body.
		// Let that HTTP refusal take precedence over envelope validation.
		if r.Method == http.MethodPost && r.Body != nil && len(r.Header.Values("Last-Event-ID")) == 0 {
			body = &rpcBody{ReadCloser: r.Body}
			wrapped := *r
			wrapped.Body = body
			r = &wrapped
		}
		next.ServeHTTP(ew, r)
		if ew.status == 0 {
			return
		}
		text := strings.TrimSpace(ew.body.String())
		ctx := r.Context()
		if ew.status == http.StatusBadRequest && body != nil {
			if code := body.refusal(text); code != 0 {
				observability.Refused(ctx, ew.status, "mcp_transport", "", rpcMessages[code])
				writeRPCError(w, ew.status, code, body.id)
				return
			}
		}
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
