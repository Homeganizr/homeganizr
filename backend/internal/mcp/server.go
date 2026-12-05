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
	"runtime/debug"
	"time"

	"github.com/modelcontextprotocol/go-sdk/jsonrpc"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/prometheus/client_golang/prometheus"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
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
	// Logger is the fallback when the call's context carries none, and the
	// SDK's own logger (at Warn and above). It never receives arguments or results.
	Logger *slog.Logger
	// Registerer receives the tool-call counter.
	Registerer prometheus.Registerer
	// RecordPanic counts and logs a panic recovered in a tool call; pass
	// observability.Metrics.RecordPanic so HTTP and MCP share one counter.
	// Nil only logs it.
	RecordPanic func(ctx context.Context, recovered any)
	// Version is reported to MCP clients.
	Version string
}

// Server is the MCP endpoint.
type Server struct {
	sdk         *sdk.Server
	api         http.Handler
	policy      ToolPolicy
	logger      *slog.Logger
	calls       *prometheus.CounterVec
	recordPanic func(ctx context.Context, recovered any)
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
		calls: prometheus.NewCounterVec(prometheus.CounterOpts{
			Name: "homeganizr_mcp_tool_calls_total",
			Help: "MCP tool calls by tool and outcome (ok, error, invalid, disabled).",
		}, []string{"tool", "outcome"}),
	}
	if s.policy == nil {
		s.policy = AllowAll{}
	}
	if s.logger == nil {
		s.logger = slog.Default()
	}
	if s.recordPanic == nil {
		s.recordPanic = func(ctx context.Context, rec any) {
			s.log(ctx).ErrorContext(ctx, "panic in handler", slog.Any("panic", rec), slog.String("stack", string(debug.Stack())))
		}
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
		if t.ReadOnly {
			tool.Annotations = &sdk.ToolAnnotations{ReadOnlyHint: true}
		}
		s.sdk.AddTool(tool, s.handler(t))
	}
	s.sdk.AddReceivingMiddleware(s.filterToolList)
	// Added last, so it is the outermost: it covers the policy and every
	// method, not only tool calls.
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
	return refuseBatches(standardErrors(fixedRPCErrors(h)))
}

// recoverMethod recovers a panic in any MCP method (tools/list, which asks
// the policy, initialize, and the rest). The SDK runs methods on its own
// goroutine, out of reach of the HTTP recoverer, so without it a panic kills
// the process. Tool calls recover in handler as well, to record their
// outcome; a panic there never reaches this one.
func (s *Server) recoverMethod(next sdk.MethodHandler) sdk.MethodHandler {
	return func(ctx context.Context, method string, req sdk.Request) (res sdk.Result, err error) {
		defer func() {
			if rec := recover(); rec != nil {
				s.recordPanic(ctx, rec)
				data, _ := json.Marshal(gen.Error{Code: "internal", Message: "internal error"})
				res, err = nil, &jsonrpc.Error{Code: jsonrpc.CodeInternalError, Message: "internal error", Data: data}
			}
		}()
		return next(ctx, method, req)
	}
}

// log is the call's logger (request id attached), or the configured one.
func (s *Server) log(ctx context.Context) *slog.Logger {
	if l := observability.Logger(ctx); l != slog.Default() {
		return l
	}
	return s.logger
}

// enabled asks the policy; an error counts as refused.
func (s *Server) enabled(ctx context.Context, tool string) bool {
	ok, err := s.policy.ToolEnabled(ctx, tool)
	if err != nil {
		s.log(ctx).ErrorContext(ctx, "mcp tool policy failed", "tool", tool, "error", err)
		return false
	}
	return ok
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
		filtered := *list
		filtered.Tools = make([]*sdk.Tool, 0, len(list.Tools))
		for _, t := range list.Tools {
			if s.enabled(ctx, t.Name) {
				filtered.Tools = append(filtered.Tools, t)
			}
		}
		return &filtered, nil
	}
}

// handler serves one tool. The SDK runs it on its own goroutine, out of reach
// of the HTTP recoverer, so it recovers here: a panic must fail the call, not
// the process.
func (s *Server) handler(t Tool) sdk.ToolHandler {
	return func(ctx context.Context, req *sdk.CallToolRequest) (result *sdk.CallToolResult, _ error) {
		start := time.Now()
		outcome := outcomeError
		defer func() {
			if rec := recover(); rec != nil {
				s.recordPanic(ctx, rec)
				result, outcome = toolError("internal", "internal error"), outcomeError
			}
			s.calls.WithLabelValues(t.Name, outcome).Inc()
			s.log(ctx).LogAttrs(ctx, slog.LevelInfo, "mcp tool call",
				slog.String("tool", t.Name),
				slog.String("outcome", outcome),
				slog.Float64("duration_ms", float64(time.Since(start).Microseconds())/1000),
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
	if !s.enabled(ctx, t.Name) {
		return toolError("tool_disabled", "this tool is not enabled"), outcomeDisabled
	}
	httpReq, err := t.request(ctx, args)
	if err != nil {
		var argErr *argumentError
		if errors.As(err, &argErr) {
			s.log(ctx).WarnContext(ctx, "mcp tool arguments refused", "tool", t.Name, "reason", argErr.message)
			return toolError("invalid_arguments", argErr.message), outcomeInvalid
		}
		s.log(ctx).ErrorContext(ctx, "mcp tool failed", "tool", t.Name, "error", err)
		return toolError("internal", "internal error"), outcomeError
	}
	w := newBufferedWriter()
	s.api.ServeHTTP(w, httpReq)
	status, body := w.result()
	switch {
	case status >= 200 && status <= 299:
		return jsonResult(body, false), outcomeOK
	case status == http.StatusBadRequest || status == http.StatusRequestEntityTooLarge:
		// What HTTP answers 400 (or 413) for: the arguments are wrong. The
		// pipeline already logged why.
		message := "the arguments were refused"
		var e gen.Error
		if json.Unmarshal(body, &e) == nil && e.Message != "" {
			message = e.Message
		}
		return toolError("invalid_arguments", message), outcomeInvalid
	default:
		return jsonResult(body, true), outcomeError
	}
}

// jsonResult wraps an API response body. The JSON is always sent as text; it
// is also structured content when it is a JSON object, the only kind MCP
// allows there. Arrays and scalars (list operations) are text only.
func jsonResult(body []byte, isError bool) *sdk.CallToolResult {
	if len(body) == 0 || !json.Valid(body) {
		text := "No content."
		if isError {
			text = "The operation failed."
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
func toolError(code, message string) *sdk.CallToolResult {
	body, _ := json.Marshal(gen.Error{Code: code, Message: message})
	return jsonResult(body, true)
}

// warnAndAbove keeps the SDK's routine Info lines (one connect and one
// disconnect per stateless call) out of the log.
func warnAndAbove(l *slog.Logger) *slog.Logger {
	return slog.New(minLevel{Handler: l.Handler(), level: slog.LevelWarn})
}

type minLevel struct {
	slog.Handler
	level slog.Level
}

func (h minLevel) Enabled(ctx context.Context, l slog.Level) bool {
	return l >= h.level && h.Handler.Enabled(ctx, l)
}

func (h minLevel) WithAttrs(attrs []slog.Attr) slog.Handler {
	return minLevel{Handler: h.Handler.WithAttrs(attrs), level: h.level}
}

func (h minLevel) WithGroup(name string) slog.Handler {
	return minLevel{Handler: h.Handler.WithGroup(name), level: h.level}
}
