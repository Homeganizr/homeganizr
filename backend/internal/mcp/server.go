// Package mcp serves the API's operations as Model Context Protocol tools.
//
// The tools themselves are generated from api/openapi.yaml (tools_gen.go, by
// tools/mcpgen); this file wires them to the official Go SDK. A tool contains
// no business rules: it builds the generated request object and calls the same
// strict-server method as the HTTP route.
package mcp

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/google/jsonschema-go/jsonschema"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/prometheus/client_golang/prometheus"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// Outcomes recorded in homeganizr_mcp_tool_calls_total.
const (
	outcomeOK       = "ok"       // the operation answered 2xx
	outcomeError    = "error"    // the operation answered non-2xx, or failed
	outcomeInvalid  = "invalid"  // the arguments did not match the input schema
	outcomeDisabled = "disabled" // the policy refused the call
)

// Config is what the MCP server needs.
type Config struct {
	// API is the same strict-server implementation the HTTP routes use.
	API gen.StrictServerInterface
	// Policy decides which tools a caller may use. Nil means AllowAll.
	Policy ToolPolicy
	// Logger receives one line per tool call. It never receives arguments or results.
	Logger *slog.Logger
	// Registerer receives the tool-call counter.
	Registerer prometheus.Registerer
	// Version is reported to MCP clients.
	Version string
}

// Server is the MCP endpoint.
type Server struct {
	sdk    *sdk.Server
	api    gen.StrictServerInterface
	policy ToolPolicy
	logger *slog.Logger
	calls  *prometheus.CounterVec
	tools  map[string]struct{}
}

// New builds the server and registers every generated tool.
func New(cfg Config) (*Server, error) {
	s := &Server{
		api:    cfg.API,
		policy: cfg.Policy,
		logger: cfg.Logger,
		tools:  map[string]struct{}{},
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
	if cfg.Registerer != nil {
		if err := cfg.Registerer.Register(s.calls); err != nil {
			return nil, fmt.Errorf("register mcp metrics: %w", err)
		}
	}

	s.sdk = sdk.NewServer(&sdk.Implementation{
		Name:    "homeganizr",
		Title:   "Homeganizr",
		Version: cfg.Version,
	}, &sdk.ServerOptions{Logger: s.logger})

	for _, gt := range generatedTools() {
		var schema jsonschema.Schema
		if err := json.Unmarshal([]byte(gt.inputSchema), &schema); err != nil {
			return nil, fmt.Errorf("tool %s: input schema: %w", gt.name, err)
		}
		resolved, err := schema.Resolve(nil)
		if err != nil {
			return nil, fmt.Errorf("tool %s: input schema: %w", gt.name, err)
		}
		tool := &sdk.Tool{
			Name:        gt.name,
			Description: gt.description,
			InputSchema: json.RawMessage(gt.inputSchema),
		}
		if gt.readOnly {
			tool.Annotations = &sdk.ToolAnnotations{ReadOnlyHint: true}
		}
		s.tools[gt.name] = struct{}{}
		s.sdk.AddTool(tool, s.handler(gt, resolved))
	}
	s.sdk.AddReceivingMiddleware(s.filterToolList)
	return s, nil
}

// Handler serves MCP over streamable HTTP. Mount it at /mcp.
func (s *Server) Handler() http.Handler {
	return sdk.NewStreamableHTTPHandler(func(*http.Request) *sdk.Server { return s.sdk }, &sdk.StreamableHTTPOptions{
		// Tools are plain request/response: no session state to keep, and any
		// backend instance can answer any call.
		Stateless:                    true,
		JSONResponse:                 true,
		PropagateRequestCancellation: true,
		Logger:                       s.logger,
	})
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
			if s.policy.ToolEnabled(ctx, t.Name) {
				filtered.Tools = append(filtered.Tools, t)
			}
		}
		return &filtered, nil
	}
}

func (s *Server) handler(gt generatedTool, schema *jsonschema.Resolved) sdk.ToolHandler {
	return func(ctx context.Context, req *sdk.CallToolRequest) (*sdk.CallToolResult, error) {
		start := time.Now()
		result, outcome := s.run(ctx, gt, schema, req.Params.Arguments)
		s.calls.WithLabelValues(gt.name, outcome).Inc()
		s.logger.LogAttrs(ctx, slog.LevelInfo, "mcp tool call",
			slog.String("tool", gt.name),
			slog.String("outcome", outcome),
			slog.Float64("duration_ms", float64(time.Since(start).Microseconds())/1000),
		)
		return result, nil
	}
}

func (s *Server) run(ctx context.Context, gt generatedTool, schema *jsonschema.Resolved, args json.RawMessage) (*sdk.CallToolResult, string) {
	if !s.policy.ToolEnabled(ctx, gt.name) {
		return toolError("tool_disabled", "this tool is not enabled"), outcomeDisabled
	}
	if len(args) == 0 {
		args = json.RawMessage(`{}`)
	}
	var instance any
	if err := json.Unmarshal(args, &instance); err != nil {
		return toolError("invalid_arguments", "arguments are not valid JSON"), outcomeInvalid
	}
	if err := schema.Validate(instance); err != nil {
		return toolError("invalid_arguments", err.Error()), outcomeInvalid
	}
	res, err := gt.call(ctx, s.api, args)
	if err != nil {
		s.logger.ErrorContext(ctx, "mcp tool failed", "tool", gt.name, "error", err)
		return toolError("internal", "internal error"), outcomeError
	}
	if res.status < 200 || res.status > 299 {
		return jsonResult(res.body, true), outcomeError
	}
	return jsonResult(res.body, false), outcomeOK
}

// jsonResult wraps an API response body: structured content when there is a
// JSON body, and the same JSON as text for clients that read only text.
func jsonResult(body []byte, isError bool) *sdk.CallToolResult {
	if len(body) == 0 || !json.Valid(body) {
		text := "No content."
		if isError {
			text = "The operation failed."
		}
		return &sdk.CallToolResult{Content: []sdk.Content{&sdk.TextContent{Text: text}}, IsError: isError}
	}
	return &sdk.CallToolResult{
		Content:           []sdk.Content{&sdk.TextContent{Text: string(body)}},
		StructuredContent: json.RawMessage(body),
		IsError:           isError,
	}
}

// toolError reports a failure in the API's standard Error shape.
func toolError(code, message string) *sdk.CallToolResult {
	body, _ := json.Marshal(gen.Error{Code: code, Message: message})
	return jsonResult(body, true)
}
