package mcp

import "context"

// ToolPolicy decides whether a tool is available to the caller behind ctx.
//
// A tool the policy refuses is left out of tools/list and is refused if
// called. This is the seam for the per-household settings ("MCP off", "this
// tool off"): the implementation arrives with households and authentication.
// Until then AllowAll is used.
type ToolPolicy interface {
	ToolEnabled(ctx context.Context, tool string) bool
}

// AllowAll enables every tool for every caller.
type AllowAll struct{}

func (AllowAll) ToolEnabled(context.Context, string) bool { return true }
