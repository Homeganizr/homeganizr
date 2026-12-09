package handler

import (
	"context"
	"errors"
	"net/http"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

// Agents is what the handler needs from the agent access service.
type Agents interface {
	Settings(ctx context.Context) (store.AgentSettings, error)
	UpdateSettings(ctx context.Context, change store.AgentSettingsChange) (store.AgentSettings, error)
	ListTokens(ctx context.Context) ([]service.AgentTokenView, error)
	CreateToken(ctx context.Context, in service.NewAgentToken) (service.CreatedAgentToken, error)
	RevokeToken(ctx context.Context, id uuid.UUID) error
}

// WithAgents gives the handler the agent access service. It returns h.
func (h *Handler) WithAgents(agents Agents) *Handler {
	h.agents = agents
	return h
}

// Error codes of the agent access operations (see the contract).
// invalid_name is shared with the account operations.
const (
	codeTooManyTokens       = "too_many_tokens"
	codeAgentTokenNotFound  = "agent_token_not_found"
	codeUnknownTool         = "unknown_tool"
	codeToolNeedsReadWrite  = "tool_needs_read_write"
	codeToolSwitchedOff     = "tool_switched_off"
	fieldTools              = "/tools"
	fieldDisabledTools      = "/disabled_tools"
	fieldAgentTokenName     = "/name"
	fieldAgentTokenAccess   = "/access"
	fieldAgentTokenLifetime = "/lifetime_days"
)

func (h *Handler) GetAgentSettings(ctx context.Context, _ gen.GetAgentSettingsRequestObject) (gen.GetAgentSettingsResponseObject, error) {
	st, err := h.agents.Settings(ctx)
	if err != nil {
		return nil, err
	}
	return gen.GetAgentSettings200JSONResponse(agentSettingsToAPI(st)), nil
}

func (h *Handler) UpdateAgentSettings(ctx context.Context, req gen.UpdateAgentSettingsRequestObject) (gen.UpdateAgentSettingsResponseObject, error) {
	var change store.AgentSettingsChange
	if req.Body != nil {
		change.Enabled = req.Body.Enabled
		change.DisabledTools = req.Body.DisabledTools
	}
	st, err := h.agents.UpdateSettings(ctx, change)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.UpdateAgentSettings200JSONResponse(agentSettingsToAPI(st)), nil
	case errors.Is(err, service.ErrNotOwner):
		return gen.UpdateAgentSettings403JSONResponse{NotHouseholdOwnerJSONResponse: notOwner(ctx)}, nil
	case errors.Is(err, service.ErrUnknownTool):
		return gen.UpdateAgentSettings422JSONResponse{UnknownToolJSONResponse: gen.UnknownToolJSONResponse(refuse(ctx, unknownTool(fieldDisabledTools)))}, nil
	case errors.As(err, &tooMany):
		return gen.UpdateAgentSettings429JSONResponse{TooManyRequestsJSONResponse: tooManyRooms(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) ListAgentTokens(ctx context.Context, _ gen.ListAgentTokensRequestObject) (gen.ListAgentTokensResponseObject, error) {
	tokens, err := h.agents.ListTokens(ctx)
	if err != nil {
		return nil, err
	}
	out := make(gen.ListAgentTokens200JSONResponse, 0, len(tokens))
	for _, t := range tokens {
		out = append(out, agentTokenToAPI(t))
	}
	return out, nil
}

func (h *Handler) CreateAgentToken(ctx context.Context, req gen.CreateAgentTokenRequestObject) (gen.CreateAgentTokenResponseObject, error) {
	var in service.NewAgentToken
	if b := req.Body; b != nil {
		in.Name, in.Access = b.Name, string(b.Access)
		if b.Tools != nil {
			// Present but empty is refused by the contract (minItems 1); kept
			// non-nil so that it can never mean "every tool".
			in.Tools = append([]string{}, *b.Tools...)
		}
		if b.LifetimeDays != nil {
			in.LifetimeDays = int(*b.LifetimeDays)
		}
	}
	created, err := h.agents.CreateToken(ctx, in)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.CreateAgentToken201JSONResponse{Token: agentTokenToAPI(created.Token), Secret: created.Secret}, nil
	case errors.Is(err, service.ErrTokenNameBlank):
		return gen.CreateAgentToken422JSONResponse(refuse(ctx, invalidTokenName(i18n.ErrorInvalidTokenNameBlank))), nil
	case errors.Is(err, service.ErrTokenNameTooLong):
		return gen.CreateAgentToken422JSONResponse(refuse(ctx, invalidTokenName(i18n.ErrorInvalidTokenNameTooLong))), nil
	case errors.Is(err, service.ErrTokenNameUnusable):
		return gen.CreateAgentToken422JSONResponse(refuse(ctx, invalidTokenName(i18n.ErrorInvalidTokenNameCharacters))), nil
	case errors.Is(err, service.ErrUnknownTool):
		return gen.CreateAgentToken422JSONResponse(refuse(ctx, unknownTool(fieldTools))), nil
	case errors.Is(err, service.ErrToolNeedsReadWrite):
		return gen.CreateAgentToken422JSONResponse(refuse(ctx, refusal{
			status: http.StatusUnprocessableEntity, code: codeToolNeedsReadWrite, field: fieldTools, id: i18n.ErrorToolNeedsReadWrite,
		})), nil
	case errors.Is(err, service.ErrToolSwitchedOff):
		return gen.CreateAgentToken422JSONResponse(refuse(ctx, refusal{
			status: http.StatusUnprocessableEntity, code: codeToolSwitchedOff, field: fieldTools, id: i18n.ErrorToolSwitchedOff,
		})), nil
	case errors.Is(err, service.ErrTooManyTokens):
		return gen.CreateAgentToken409JSONResponse(refuse(ctx, refusal{
			status: http.StatusConflict, code: codeTooManyTokens, id: i18n.ErrorTooManyTokens,
		})), nil
	case errors.Is(err, service.ErrInvalidAccess):
		// The contract's enum refuses it first; kept so that the service's
		// answer is never a failure.
		return gen.CreateAgentToken400JSONResponse(refuse(ctx, refusal{
			status: http.StatusBadRequest, code: codeInvalidRequest, field: fieldAgentTokenAccess, id: i18n.ErrorInvalidRequestBodyUndecodable,
		})), nil
	case errors.Is(err, service.ErrInvalidLifetime):
		return gen.CreateAgentToken400JSONResponse(refuse(ctx, refusal{
			status: http.StatusBadRequest, code: codeInvalidRequest, field: fieldAgentTokenLifetime, id: i18n.ErrorInvalidRequestBodyUndecodable,
		})), nil
	case errors.As(err, &tooMany):
		return gen.CreateAgentToken429JSONResponse{TooManyRequestsJSONResponse: tooManyRooms(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) RevokeAgentToken(ctx context.Context, req gen.RevokeAgentTokenRequestObject) (gen.RevokeAgentTokenResponseObject, error) {
	err := h.agents.RevokeToken(ctx, req.AgentTokenId)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.RevokeAgentToken204Response{}, nil
	case errors.Is(err, service.ErrAgentTokenNotFound):
		return gen.RevokeAgentToken404JSONResponse(refuse(ctx, refusal{
			status: http.StatusNotFound, code: codeAgentTokenNotFound, id: i18n.ErrorAgentTokenNotFound,
		})), nil
	case errors.As(err, &tooMany):
		return gen.RevokeAgentToken429JSONResponse{TooManyRequestsJSONResponse: tooManyRooms(ctx, tooMany)}, nil
	}
	return nil, err
}

func invalidTokenName(id i18n.MessageID) refusal {
	return refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: fieldAgentTokenName, id: id}
}

func unknownTool(field string) refusal {
	return refusal{status: http.StatusUnprocessableEntity, code: codeUnknownTool, field: field, id: i18n.ErrorUnknownTool}
}

// agentSettingsToAPI is the household's limits with the whole catalogue.
func agentSettingsToAPI(st store.AgentSettings) gen.AgentSettings {
	all := toolcatalog.All()
	tools := make([]gen.AgentTool, 0, len(all))
	for _, t := range all {
		tools = append(tools, gen.AgentTool{Name: t.Name, Group: gen.AgentToolGroup(t.Group), Changes: !t.ReadOnly})
	}
	disabled := st.DisabledTools
	if disabled == nil {
		disabled = []string{}
	}
	return gen.AgentSettings{Enabled: st.Enabled, DisabledTools: disabled, Tools: tools}
}

func agentTokenToAPI(t service.AgentTokenView) gen.AgentToken {
	tools := t.Tools
	if tools == nil {
		tools = []string{}
	}
	return gen.AgentToken{
		Id: t.ID, Name: t.Name, Access: gen.AgentAccess(t.Access), Tools: tools, State: gen.AgentTokenState(t.State),
		CreatedAt: t.CreatedAt, ExpiresAt: t.ExpiresAt, LastUsedAt: t.LastUsedAt, RevokedAt: t.RevokedAt,
	}
}
