// Package toolcatalog is the catalogue of the MCP tools an agent can be
// given: every tool whose operation needs a member, with the group the House
// screen shows it in and whether it changes something, and the names of the
// public tools, which are always available. It is generated from the API
// contract by mcpgen (catalog_gen.go), so the household's limits, a token's
// scope and the screen never hard-code the list.
package toolcatalog

import "slices"

// Group is the group a tool is shown in (the contract's AgentToolGroup).
type Group string

// Tool is one tool an agent can be given.
type Tool struct {
	// Name is the MCP tool's name (the operationId in snake_case).
	Name  string
	Group Group
	// ReadOnly is false for a tool that changes something: a read-only token
	// never has it.
	ReadOnly bool
}

var (
	groups = generatedGroups()
	tools  = generatedTools()
	public = generatedPublic()
	byName = func() map[string]Tool {
		m := make(map[string]Tool, len(tools))
		for _, t := range tools {
			m[t.Name] = t
		}
		return m
	}()
)

// Groups returns the groups, in the order the screen shows them.
func Groups() []Group { return slices.Clone(groups) }

// All returns every tool that needs a member, by group (in the order of
// Groups) and by name within a group.
func All() []Tool { return slices.Clone(tools) }

// Lookup returns the tool named name, and false when no tool that needs a
// member has that name (a public tool included).
func Lookup(name string) (Tool, bool) {
	t, ok := byName[name]
	return t, ok
}

// Public reports whether name is a public tool: its operation needs no
// member, so it is available to every caller and no limit applies to it.
func Public(name string) bool { return slices.Contains(public, name) }

// Order returns names known to the catalogue in the catalogue's order, each
// once; names it does not know are left out.
func Order(names []string) []string {
	want := make(map[string]bool, len(names))
	for _, n := range names {
		want[n] = true
	}
	out := make([]string, 0, len(names))
	for _, t := range tools {
		if want[t.Name] {
			out = append(out, t.Name)
		}
	}
	return out
}
