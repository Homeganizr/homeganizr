package mcp

import (
	"context"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// ToolPolicy decides whether a tool is available to the caller behind ctx.
//
// A tool the policy refuses is left out of tools/list and is refused if
// called. This is the seam for the per-household settings ("MCP off", "this
// tool off"): production uses service.AgentPolicy; AllowAll is the default.
//
// An error (the settings could not be read) counts as refused: a failing
// lookup must never open every tool. A call refused that way answers
// unavailable (try again shortly), never tool_disabled, and the failure is
// logged once per request.
type ToolPolicy interface {
	ToolEnabled(ctx context.Context, tool string) (bool, error)
}

// AllowAll enables every tool for every caller.
type AllowAll struct{}

func (AllowAll) ToolEnabled(context.Context, string) (bool, error) { return true, nil }

// ReasonedToolPolicy is a policy that also says why it refuses a tool: the
// error code and message a refused call answers with. A policy without it
// refuses with tool_disabled.
type ReasonedToolPolicy interface {
	ToolPolicy
	// ToolRefusal returns the refusal's code and message, or "" when the
	// tool is available. An error counts as refused (code unavailable).
	ToolRefusal(ctx context.Context, tool string) (code string, message i18n.MessageID, err error)
}

// ScopedToolPolicy is a policy that keeps what it read for one request
// (one tools/list or one tool call), and no longer.
type ScopedToolPolicy interface {
	ToolPolicy
	// Scope returns the context the request's questions are asked with.
	Scope(ctx context.Context) context.Context
}
