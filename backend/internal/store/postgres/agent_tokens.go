package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// AgentTokenRepository stores access tokens.
type AgentTokenRepository struct{}

func NewAgentTokenRepository() *AgentTokenRepository { return &AgentTokenRepository{} }

func (r *AgentTokenRepository) CountActive(ctx context.Context, memberID uuid.UUID, now time.Time) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountActiveAgentTokens(ctx, gen.CountActiveAgentTokensParams{MemberID: memberID, Now: now})
	return int(n), err
}

func (r *AgentTokenRepository) CountCreatedSince(ctx context.Context, memberID uuid.UUID, since time.Time) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountRecentAgentTokens(ctx, gen.CountRecentAgentTokensParams{MemberID: memberID, Since: since})
	return int(n), err
}

func (r *AgentTokenRepository) Create(ctx context.Context, t store.NewAgentToken) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.CreateAgentToken(ctx, gen.CreateAgentTokenParams(t))
}

func (r *AgentTokenRepository) List(ctx context.Context, memberID uuid.UUID, now, listedSince time.Time, limit int) ([]store.AgentToken, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListAgentTokens(ctx, gen.ListAgentTokensParams{
		MemberID: memberID, ListedSince: listedSince, Now: now, MaxRows: clampInt32(limit),
	})
	if err != nil {
		return nil, err
	}
	out := make([]store.AgentToken, len(rows))
	for i, row := range rows {
		out[i] = store.AgentToken(row)
	}
	return out, nil
}

func (r *AgentTokenRepository) Get(ctx context.Context, memberID, id uuid.UUID) (store.AgentToken, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.AgentToken{}, err
	}
	row, err := q.GetAgentTokenForUpdate(ctx, gen.GetAgentTokenForUpdateParams{MemberID: memberID, ID: id})
	return store.AgentToken(row), notFound(err)
}

func (r *AgentTokenRepository) Revoke(ctx context.Context, memberID, id uuid.UUID, at time.Time) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.RevokeAgentToken(ctx, gen.RevokeAgentTokenParams{MemberID: memberID, ID: id, At: at})
	return n > 0, err
}

func (r *AgentTokenRepository) Touch(ctx context.Context, id uuid.UUID, at, usedBefore time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.TouchAgentToken(ctx, gen.TouchAgentTokenParams{ID: id, At: at, UsedBefore: usedBefore})
}

func (r *AgentTokenRepository) GetByHash(ctx context.Context, tokenHash []byte) (store.AgentTokenGrant, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.AgentTokenGrant{}, err
	}
	row, err := q.GetAgentTokenByHash(ctx, tokenHash)
	return store.AgentTokenGrant(row), notFound(err)
}
