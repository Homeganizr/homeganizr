package service

import (
	"context"
	"fmt"
	"slices"
	"sync"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

// AgentPolicy decides which tools the caller of the agent endpoint may use
// (the MCP server's tool policy). A tool is available when the household
// has agent access on, has not switched the tool off, the caller's token was
// given the tool, and the token may change things or the tool only reads.
// The public tools (the health check) are available to anyone.
//
// The household's limits are read again for every request, never kept
// longer: a change applies to every token from its next call. Within one
// request (Scope) they are read once.
type AgentPolicy struct {
	Agents *AgentService
}

// ToolEnabled reports whether the tool is available to the caller.
func (p AgentPolicy) ToolEnabled(ctx context.Context, tool string) (bool, error) {
	code, _, err := p.ToolRefusal(ctx, tool)
	if err != nil {
		return false, err
	}
	return code == "", nil
}

// ToolRefusal returns why the tool is refused to the caller, as an error
// code (the Refusal constants) and its message; "" when it is available. An
// error (the limits could not be read, a tool the catalogue does not know)
// means refused: the caller logs it.
func (p AgentPolicy) ToolRefusal(ctx context.Context, tool string) (string, i18n.MessageID, error) {
	if toolcatalog.Public(tool) {
		return "", "", nil
	}
	t, known := toolcatalog.Lookup(tool)
	if !known {
		return "", "", fmt.Errorf("tool %q is not in the catalogue", tool)
	}
	id, ok := auth.From(ctx)
	if !ok || id.Agent == nil {
		return RefusalNotSignedIn, i18n.ErrorNotSignedIn, nil
	}
	st, err := p.settings(ctx)
	if err != nil {
		return "", "", err
	}
	switch {
	case !st.Enabled:
		return RefusalAgentAccessOff, i18n.ErrorAgentAccessOff, nil
	case slices.Contains(st.DisabledTools, tool):
		return RefusalToolDisabled, i18n.ErrorToolDisabled, nil
	case !id.Agent.Has(tool), id.Agent.ReadOnly && !t.ReadOnly:
		// A read-only token holding a tool that changes something cannot be
		// created; this is the defence should one exist anyway.
		return RefusalToolNotOnToken, i18n.ErrorToolNotOnToken, nil
	}
	return "", "", nil
}

// Scope returns ctx with room for the household's limits, so that the
// requests's tools/list, or tool call, reads them once.
func (p AgentPolicy) Scope(ctx context.Context) context.Context {
	if _, ok := ctx.Value(settingsMemoKey{}).(*settingsMemo); ok {
		return ctx
	}
	return context.WithValue(ctx, settingsMemoKey{}, &settingsMemo{})
}

type settingsMemoKey struct{}

// settingsMemo holds the household's limits as one request read them.
type settingsMemo struct {
	once sync.Once
	st   store.AgentSettings
	err  error
}

// settings reads the household's limits, once per Scope.
func (p AgentPolicy) settings(ctx context.Context) (store.AgentSettings, error) {
	memo, ok := ctx.Value(settingsMemoKey{}).(*settingsMemo)
	if !ok {
		return p.Agents.readSettings(ctx)
	}
	memo.once.Do(func() { memo.st, memo.err = p.Agents.readSettings(ctx) })
	return memo.st, memo.err
}

// Authenticator identifies the member behind any proof the pipeline's
// carriers find: a session (the app) or an access token (an agent, through
// the agent endpoint).
type Authenticator struct {
	Sessions *AccountService
	Tokens   *AgentService
}

// Authenticate dispatches on the proof's kind.
func (a Authenticator) Authenticate(ctx context.Context, proof auth.Proof, renew bool) (auth.Identity, bool, error) {
	switch proof.Kind {
	case auth.KindSession:
		return a.Sessions.Authenticate(ctx, proof, renew)
	case auth.KindAgentToken:
		return a.Tokens.Authenticate(ctx, proof, renew)
	}
	return auth.Identity{}, false, auth.ErrNotSignedIn
}
