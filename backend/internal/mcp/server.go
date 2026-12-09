// Package mcp serves the API's operations as Model Context Protocol tools.
//
// The tools themselves are generated from api/openapi.yaml (tools_gen.go, by
// tools/mcpgen); this file wires them to the official Go SDK. A tool contains
// no rules of its own: a call becomes the HTTP request for its operation and
// goes through the same API pipeline (api.NewHandler) as an HTTP request, with
// the same validation, middlewares, handler and error answers.
package mcp

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/modelcontextprotocol/go-sdk/jsonrpc"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/prometheus/client_golang/prometheus"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Outcomes recorded in homeganizr_mcp_tool_calls_total.
const (
	outcomeOK       = "ok"       // the operation answered 2xx
	outcomeError    = "error"    // the operation answered another status, failed or panicked
	outcomeInvalid  = "invalid"  // the arguments were refused, as HTTP would refuse the request (400, 413)
	outcomeDisabled = "disabled" // the policy refused the call
)

// Config is what the MCP server needs.
type Config struct {
	// API is the API pipeline (api.NewHandler): the very handler the HTTP
	// routes are served by. Tool calls reach operations only through it.
	API http.Handler
	// Tools are the tools to serve. Nil means the tools generated from the
	// contract (tools_gen.go).
	Tools []Tool
	// Policy decides which tools a caller may use. Nil means AllowAll.
	Policy ToolPolicy
	// Logger is used when a call's context carries none (the HTTP middleware
	// normally puts one there), and is the SDK's own logger (at Warn and
	// above). Nil means observability.Fallback. Nothing logs arguments or
	// results.
	Logger *slog.Logger
	// Registerer receives the tool-call counter.
	Registerer prometheus.Registerer
	// RecordPanic counts and logs a panic recovered in a tool call; pass
	// observability.Metrics.RecordPanic so HTTP and MCP share one counter.
	// Nil only logs it.
	RecordPanic func(ctx context.Context, recovered any)
	// Version is reported to MCP clients.
	Version string
	// Gate wraps the endpoint, outermost: it authenticates the caller (the
	// access token) before any MCP message is read. Nil means none.
	Gate func(http.Handler) http.Handler
}

// Server is the MCP endpoint.
type Server struct {
	sdk         *sdk.Server
	api         http.Handler
	policy      ToolPolicy
	logger      *slog.Logger
	calls       *prometheus.CounterVec
	recordPanic func(ctx context.Context, recovered any)
	gate        func(http.Handler) http.Handler
}

// New builds the server and registers every tool.
func New(cfg Config) (*Server, error) {
	if cfg.API == nil {
		return nil, errors.New("mcp: no API handler")
	}
	s := &Server{
		api:         cfg.API,
		policy:      cfg.Policy,
		logger:      cfg.Logger,
		recordPanic: cfg.RecordPanic,
		gate:        cfg.Gate,
		calls: prometheus.NewCounterVec(prometheus.CounterOpts{
			Name: "homeganizr_mcp_tool_calls_total",
			Help: "MCP tool calls by tool and outcome (ok, error, invalid, disabled).",
		}, []string{"tool", "outcome"}),
	}
	if s.policy == nil {
		s.policy = AllowAll{}
	}
	if s.logger == nil {
		s.logger = observability.Fallback()
	}
	if s.recordPanic == nil {
		s.recordPanic = observability.LogPanic
	}
	if cfg.Registerer != nil {
		if err := cfg.Registerer.Register(s.calls); err != nil {
			return nil, fmt.Errorf("register mcp metrics: %w", err)
		}
	}

	s.sdk = sdk.NewServer(&sdk.Implementation{
		Name:    "homeganizr",
		Title:   "Homeganizr",
		Version: cfg.Version,
	}, &sdk.ServerOptions{Logger: warnAndAbove(s.logger)})

	tools := cfg.Tools
	if tools == nil {
		tools = generatedTools()
	}
	for _, t := range tools {
		if t.OperationID == "" {
			return nil, fmt.Errorf("tool %s: no operation id", t.Name)
		}
		var schema map[string]any
		if err := json.Unmarshal([]byte(t.InputSchema), &schema); err != nil {
			return nil, fmt.Errorf("tool %s: input schema: %w", t.Name, err)
		}
		if schema["type"] != "object" {
			return nil, fmt.Errorf("tool %s: input schema must be of type object", t.Name)
		}
		tool := &sdk.Tool{
			Name:        t.Name,
			Description: t.Description,
			InputSchema: json.RawMessage(t.InputSchema),
		}
		// The hints tell an agent what a call does: a read changes nothing; a
		// change either removes something (DELETE) or only adds and edits.
		if t.ReadOnly {
			tool.Annotations = &sdk.ToolAnnotations{ReadOnlyHint: true}
		} else {
			destructive := t.Destructive
			tool.Annotations = &sdk.ToolAnnotations{DestructiveHint: &destructive}
		}
		s.sdk.AddTool(tool, s.handler(t))
	}
	s.sdk.AddReceivingMiddleware(s.filterToolList)
	s.sdk.AddReceivingMiddleware(s.logMethod)
	// Added last, so it is the outermost: it covers the policy, the logging
	// and every method, not only tool calls. It also gives the method a
	// logger when its context has none.
	s.sdk.AddReceivingMiddleware(s.recoverMethod)
	return s, nil
}

// Handler serves MCP over streamable HTTP. Mount it at /mcp.
//
// One HTTP request carries one JSON-RPC message: batches are refused (see
// refuseBatches), so a request is one call, one pipeline run, and one
// request for whatever limits requests at the edge.
func (s *Server) Handler() http.Handler {
	h := sdk.NewStreamableHTTPHandler(func(*http.Request) *sdk.Server { return s.sdk }, &sdk.StreamableHTTPOptions{
		// Tools are plain request/response: no session state to keep, and any
		// backend instance can answer any call.
		Stateless:                    true,
		JSONResponse:                 true,
		PropagateRequestCancellation: true,
		Logger:                       warnAndAbove(s.logger),
	})
	served := s.withRequestLogger(refuseBatches(standardErrors(fixedRPCErrors(h))))
	if s.gate == nil {
		return served
	}
	return s.withRequestLogger(s.gate(served))
}

// withRequestLogger gives a request the configured logger when its context
// has none (the endpoint served without the HTTP middleware, as in tests).
func (s *Server) withRequestLogger(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !observability.HasLogger(r.Context()) {
			r = r.WithContext(observability.WithLogger(r.Context(), s.logger))
		}
		next.ServeHTTP(w, r)
	})
}

// recoverMethod recovers a panic in any MCP method (tools/list, which asks
// the policy, initialize, and the rest). The SDK runs methods on its own
// goroutine, out of reach of the HTTP recoverer, so without it a panic kills
// the process. Tool calls recover in handler as well, to record their
// outcome; a panic there never reaches this one.
func (s *Server) recoverMethod(next sdk.MethodHandler) sdk.MethodHandler {
	return func(ctx context.Context, method string, req sdk.Request) (res sdk.Result, err error) {
		ctx = s.withLogger(ctx)
		defer func() {
			if rec := recover(); rec != nil {
				s.recordPanic(ctx, rec)
				// Marshalling a struct of two strings cannot fail.
				data, _ := json.Marshal(gen.Error{Code: "internal", Message: i18n.RenderContext(ctx, i18n.ErrorInternalUnexpected, nil)})
				res, err = nil, &jsonrpc.Error{Code: jsonrpc.CodeInternalError, Message: "internal error", Data: data}
			}
		}()
		return next(ctx, method, req)
	}
}

// withLogger makes sure ctx carries a logger: the HTTP middleware's when
// there is one, the configured one otherwise.
func (s *Server) withLogger(ctx context.Context) context.Context {
	if observability.HasLogger(ctx) {
		return ctx
	}
	return observability.WithLogger(ctx, s.logger)
}

// knownMethods bounds the MCP method names that reach the log: the name is
// chosen by the client, so anything else is logged as "other".
var knownMethods = map[string]bool{
	"initialize": true, "server/discover": true, "ping": true, "tools/list": true, "tools/call": true,
	"notifications/initialized": true, "notifications/cancelled": true,
	"resources/list": true, "prompts/list": true, "logging/setLevel": true,
	"completion/complete": true,
}

func methodLabel(method string) string {
	if knownMethods[method] {
		return method
	}
	return "other"
}

// logMethod logs the session lifecycle and every refused MCP method.
// The server is stateless: a client opens a session with initialize (older
// protocol versions) or server/discover (newer ones), and there is no close
// to observe (a client sends none when the server gives no session id).
// Tool calls log their own lines (see handler).
func (s *Server) logMethod(next sdk.MethodHandler) sdk.MethodHandler {
	return func(ctx context.Context, method string, req sdk.Request) (sdk.Result, error) {
		res, err := next(ctx, method, req)
		log := observability.FromContext(ctx)
		switch {
		case err != nil:
			code := int64(jsonrpc.CodeInternalError)
			var rpcErr *jsonrpc.Error
			isRPC := errors.As(err, &rpcErr)
			if isRPC {
				code = rpcErr.Code
			}
			attrs := []slog.Attr{slog.String(keyMCPMethod, methodLabel(method)), slog.Int64(keyRPCCode, code)}
			if code != jsonrpc.CodeInternalError {
				// A refusal. The SDK's message can quote the request (the
				// unknown tool's name): only the method and the code are
				// logged.
				log.LogAttrs(ctx, slog.LevelWarn, "mcp request refused", attrs...)
				break
			}
			// A failure, not a refusal. A Go error (not a JSON-RPC answer)
			// is the server's own and is logged with its chain; a JSON-RPC
			// error's message is the SDK's and is not.
			if !isRPC {
				attrs = append(attrs, observability.Err(err))
			}
			log.LogAttrs(ctx, slog.LevelError, "mcp method failed", attrs...)
		case method == "initialize" || method == "server/discover":
			log.LogAttrs(ctx, slog.LevelInfo, "mcp session opened", slog.String(keyMCPMethod, method))
		}
		return res, err
	}
}

// Keys of the MCP lines.
const (
	keyMCPMethod = "mcp_method"
	keyRPCCode   = "rpc_code"
	keyHidden    = "hidden"
)

// refusal asks the policy why the tool is refused: "" when it is available.
// An error counts as refused, with refusedUnavailable (the tool cannot be
// checked right now, not that it is switched off), and is returned for the
// caller to log once per request: a failing policy never opens a tool.
func (s *Server) refusal(ctx context.Context, tool string) (string, i18n.MessageID, error) {
	code, message := "", i18n.MessageID("")
	var err error
	if p, ok := s.policy.(ReasonedToolPolicy); ok {
		code, message, err = p.ToolRefusal(ctx, tool)
	} else {
		var enabled bool
		enabled, err = s.policy.ToolEnabled(ctx, tool)
		if !enabled {
			code, message = refusedDisabled, i18n.ErrorToolDisabled
		}
	}
	if err != nil {
		return refusedUnavailable, i18n.ErrorToolCheckUnavailable, err
	}
	if code != "" && message == "" {
		message = i18n.ErrorToolDisabled
	}
	return code, message, nil
}

// The refusal of a policy that gives no reason, and of a policy that fails:
// a temporary failure, in the style of the API's unavailable answers.
const (
	refusedDisabled    = "tool_disabled"
	refusedUnavailable = "unavailable"
)

// logPolicyFailure logs that the policy failed, once per request: a
// tools/list asks about every tool, and one failure to read the limits
// would otherwise be a line per tool.
func logPolicyFailure(ctx context.Context, tool string, err error) {
	attrs := []slog.Attr{observability.Err(err)}
	if tool != "" {
		attrs = append(attrs, slog.String(observability.KeyTool, tool))
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "mcp tool policy failed", attrs...)
}

// scope gives the policy its per-request context, when it keeps one.
func (s *Server) scope(ctx context.Context) context.Context {
	if p, ok := s.policy.(ScopedToolPolicy); ok {
		return p.Scope(ctx)
	}
	return ctx
}

// filterToolList leaves tools the policy refuses out of tools/list.
func (s *Server) filterToolList(next sdk.MethodHandler) sdk.MethodHandler {
	return func(ctx context.Context, method string, req sdk.Request) (sdk.Result, error) {
		res, err := next(ctx, method, req)
		if err != nil || method != "tools/list" {
			return res, err
		}
		list, ok := res.(*sdk.ListToolsResult)
		if !ok {
			return res, nil
		}
		ctx = s.scope(ctx)
		filtered := *list
		filtered.Tools = make([]*sdk.Tool, 0, len(list.Tools))
		var failed error
		for _, t := range list.Tools {
			code, _, err := s.refusal(ctx, t.Name)
			if err != nil && failed == nil {
				failed = err
			}
			if code == "" {
				filtered.Tools = append(filtered.Tools, t)
			}
		}
		if failed != nil {
			logPolicyFailure(ctx, "", failed)
		}
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "mcp tools listed",
			slog.Int(observability.KeyCount, len(filtered.Tools)), slog.Int(keyHidden, len(list.Tools)-len(filtered.Tools)))
		return &filtered, nil
	}
}

// handler serves one tool. The SDK runs it on its own goroutine, out of reach
// of the HTTP recoverer, so it recovers here: a panic must fail the call, not
// the process.
//
// Each call gets a request id of its own (the HTTP request's id is kept as
// its parent), a Debug line when it is dispatched and one Info line when it
// completes. Arguments and results are never logged.
func (s *Server) handler(t Tool) sdk.ToolHandler {
	return func(ctx context.Context, req *sdk.CallToolRequest) (result *sdk.CallToolResult, _ error) {
		ctx, _ = observability.WithChildRequestID(s.withLogger(ctx))
		log := observability.FromContext(ctx)
		start := time.Now()
		outcome := outcomeError
		log.LogAttrs(ctx, slog.LevelDebug, "mcp tool dispatched",
			slog.String(observability.KeyTool, t.Name), slog.String(observability.KeyOperation, t.OperationID))
		defer func() {
			if rec := recover(); rec != nil {
				s.recordPanic(ctx, rec)
				result, outcome = toolError(ctx, "internal", i18n.RenderContext(ctx, i18n.ErrorInternalUnexpected, nil)), outcomeError
			}
			s.calls.WithLabelValues(t.Name, outcome).Inc()
			log.LogAttrs(ctx, slog.LevelInfo, "mcp tool call",
				slog.String(observability.KeyTool, t.Name),
				slog.String(observability.KeyOutcome, outcome),
				observability.DurationMS(time.Since(start)),
			)
		}()
		var args json.RawMessage
		if req != nil && req.Params != nil {
			args = req.Params.Arguments
		}
		result, outcome = s.run(ctx, t, args)
		return result, nil
	}
}

func (s *Server) run(ctx context.Context, t Tool, args json.RawMessage) (*sdk.CallToolResult, string) {
	log := observability.FromContext(ctx)
	if code, message, err := s.refusal(s.scope(ctx), t.Name); err != nil {
		logPolicyFailure(ctx, t.Name, err)
		return toolError(ctx, code, i18n.RenderContext(ctx, message, nil)), outcomeError
	} else if code != "" {
		log.LogAttrs(ctx, slog.LevelWarn, "mcp tool refused",
			slog.String(observability.KeyTool, t.Name), slog.String(observability.KeyRule, code))
		return toolError(ctx, code, i18n.RenderContext(ctx, message, nil)), outcomeDisabled
	}
	httpReq, err := t.request(ctx, args)
	if err != nil {
		var argErr *argumentError
		if errors.As(err, &argErr) {
			// The message names the argument, from the contract, never its
			// value. The reason logged is its English text.
			log.LogAttrs(ctx, slog.LevelWarn, "mcp tool refused",
				slog.String(observability.KeyTool, t.Name), slog.String(observability.KeyRule, "invalid_arguments"),
				slog.String(observability.KeyReason, argErr.Error()))
			return toolError(ctx, "invalid_arguments", i18n.RenderContext(ctx, argErr.id, argErr.data)), outcomeInvalid
		}
		log.LogAttrs(ctx, slog.LevelError, "mcp tool failed", slog.String(observability.KeyTool, t.Name), observability.Err(err))
		return toolError(ctx, "internal", i18n.RenderContext(ctx, i18n.ErrorInternalUnexpected, nil)), outcomeError
	}
	w := newBufferedWriter()
	s.api.ServeHTTP(w, httpReq)
	status, body := w.result()
	switch {
	case status >= 200 && status <= 299:
		return jsonResult(ctx, body, false), outcomeOK
	case status == http.StatusBadRequest || status == http.StatusRequestEntityTooLarge:
		// What HTTP answers 400 (or 413) for: the arguments are wrong. The
		// pipeline already logged why.
		message := i18n.RenderContext(ctx, i18n.ErrorInvalidArgumentsRefused, nil)
		var e gen.Error
		if json.Unmarshal(body, &e) == nil && e.Message != "" {
			message = e.Message
		}
		return toolError(ctx, "invalid_arguments", message), outcomeInvalid
	default:
		return jsonResult(ctx, body, true), outcomeError
	}
}

// jsonResult wraps an API response body. The JSON is always sent as text; it
// is also structured content when it is a JSON object, the only kind MCP
// allows there. Arrays and scalars (list operations) are text only. A body
// that is not JSON is replaced by a text in the call's language.
func jsonResult(ctx context.Context, body []byte, isError bool) *sdk.CallToolResult {
	if len(body) == 0 || !json.Valid(body) {
		text := i18n.RenderContext(ctx, i18n.MCPResultNoContent, nil)
		if isError {
			text = i18n.RenderContext(ctx, i18n.MCPResultFailed, nil)
		}
		return &sdk.CallToolResult{Content: []sdk.Content{&sdk.TextContent{Text: text}}, IsError: isError}
	}
	res := &sdk.CallToolResult{
		Content: []sdk.Content{&sdk.TextContent{Text: string(body)}},
		IsError: isError,
	}
	if body[0] == '{' {
		res.StructuredContent = json.RawMessage(body)
	}
	return res
}

// toolError reports a failure in the API's standard Error shape.
func toolError(ctx context.Context, code, message string) *sdk.CallToolResult {
	// Marshalling a struct of two strings cannot fail.
	body, _ := json.Marshal(gen.Error{Code: code, Message: message})
	return jsonResult(ctx, body, true)
}

// warnAndAbove keeps the SDK's routine Info lines (one connect and one
// disconnect per stateless call) out of the log.
func warnAndAbove(l *slog.Logger) *slog.Logger { return observability.AtLeast(l, slog.LevelWarn) }
