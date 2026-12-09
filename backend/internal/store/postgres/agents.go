package postgres

import (
	"context"
	"errors"
	"math"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// AgentTokenRepository stores access tokens. It takes its queries from the
// household transaction in the context (Transactor.Do), except GetByHash,
// which runs in the identity transaction (IdentityTransactor.Do) presenting
// the token's hash.
type AgentTokenRepository struct{}

func NewAgentTokenRepository() *AgentTokenRepository { return &AgentTokenRepository{} }

func (r *AgentTokenRepository) LockOwner(ctx context.Context, memberID uuid.UUID) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	_, err = q.LockAgentTokenOwner(ctx, gen.LockAgentTokenOwnerParams{HouseholdID: household, ID: memberID})
	return notFound(err)
}

func (r *AgentTokenRepository) CountActive(ctx context.Context, memberID uuid.UUID, now time.Time) (int, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountActiveAgentTokens(ctx, gen.CountActiveAgentTokensParams{HouseholdID: household, MemberID: memberID, Now: now})
	return int(n), err
}

func (r *AgentTokenRepository) CountCreatedSince(ctx context.Context, memberID uuid.UUID, since time.Time) (int, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountRecentAgentTokens(ctx, gen.CountRecentAgentTokensParams{HouseholdID: household, MemberID: memberID, Since: since})
	return int(n), err
}

func (r *AgentTokenRepository) Create(ctx context.Context, t store.NewAgentToken) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return q.CreateAgentToken(ctx, gen.CreateAgentTokenParams{
		ID: t.ID, HouseholdID: household, MemberID: t.MemberID, TokenHash: t.TokenHash, Name: t.Name,
		Access: t.Access, Tools: t.Tools, CreatedAt: t.CreatedAt, ExpiresAt: t.ExpiresAt,
	})
}

func (r *AgentTokenRepository) List(ctx context.Context, memberID uuid.UUID, now, listedSince time.Time, limit int) ([]store.AgentToken, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListAgentTokens(ctx, gen.ListAgentTokensParams{
		HouseholdID: household, MemberID: memberID, ListedSince: listedSince, Now: now, MaxRows: int32(min(max(limit, 0), math.MaxInt32)), //nolint:gosec // clamped to int32 just before
	})
	if err != nil {
		return nil, err
	}
	out := make([]store.AgentToken, 0, len(rows))
	for _, row := range rows {
		out = append(out, store.AgentToken{
			ID: row.ID, MemberID: row.MemberID, Name: row.Name, Access: row.Access, Tools: row.Tools,
			CreatedAt: row.CreatedAt, ExpiresAt: row.ExpiresAt, LastUsedAt: row.LastUsedAt, RevokedAt: row.RevokedAt,
		})
	}
	return out, nil
}

func (r *AgentTokenRepository) Get(ctx context.Context, memberID, id uuid.UUID) (store.AgentToken, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.AgentToken{}, err
	}
	row, err := q.GetAgentToken(ctx, gen.GetAgentTokenParams{HouseholdID: household, MemberID: memberID, ID: id})
	if err != nil {
		return store.AgentToken{}, notFound(err)
	}
	return store.AgentToken{
		ID: row.ID, MemberID: row.MemberID, Name: row.Name, Access: row.Access, Tools: row.Tools,
		CreatedAt: row.CreatedAt, ExpiresAt: row.ExpiresAt, LastUsedAt: row.LastUsedAt, RevokedAt: row.RevokedAt,
	}, nil
}

func (r *AgentTokenRepository) Revoke(ctx context.Context, memberID, id uuid.UUID, at time.Time) (bool, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.RevokeAgentToken(ctx, gen.RevokeAgentTokenParams{HouseholdID: household, MemberID: memberID, ID: id, At: at})
	return n > 0, err
}

func (r *AgentTokenRepository) Touch(ctx context.Context, id uuid.UUID, at, usedBefore time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return q.TouchAgentToken(ctx, gen.TouchAgentTokenParams{HouseholdID: household, ID: id, At: at, UsedBefore: usedBefore})
}

func (r *AgentTokenRepository) GetByHash(ctx context.Context, tokenHash []byte) (store.AgentTokenGrant, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return store.AgentTokenGrant{}, err
	}
	row, err := q.GetAgentTokenByHash(ctx, tokenHash)
	if err != nil {
		return store.AgentTokenGrant{}, notFound(err)
	}
	return store.AgentTokenGrant{
		ID: row.ID, HouseholdID: row.HouseholdID, MemberID: row.MemberID, Access: row.Access, Tools: row.Tools,
		ExpiresAt: row.ExpiresAt, LastUsedAt: row.LastUsedAt, RevokedAt: row.RevokedAt,
	}, nil
}

func (r *HouseholdRepository) GetAgentSettings(ctx context.Context) (store.AgentSettings, error) {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return store.AgentSettings{}, err
	}
	row, err := q.GetAgentSettings(ctx, id)
	if err != nil {
		return store.AgentSettings{}, notFound(err)
	}
	return store.AgentSettings{Enabled: row.AgentAccessEnabled, DisabledTools: row.AgentDisabledTools, Version: row.AgentSettingsVersion}, nil
}

func (r *HouseholdRepository) UpdateAgentSettings(ctx context.Context, change store.AgentSettingsChange) (store.AgentSettings, bool, error) {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return store.AgentSettings{}, false, err
	}
	// Never nil: a NULL list would switch every tool back on (t <> ALL
	// (NULL) is never true).
	row, err := q.UpdateAgentSettings(ctx, gen.UpdateAgentSettingsParams{
		ID: id, Enabled: change.Enabled,
		SwitchOff: append([]string{}, change.SwitchOff...), SwitchOn: append([]string{}, change.SwitchOn...),
	})
	if errors.Is(err, pgx.ErrNoRows) {
		// No row written: the change would leave everything as it is (or
		// there is no household, which the read below reports).
		st, err := r.GetAgentSettings(ctx)
		return st, false, err
	}
	if err != nil {
		return store.AgentSettings{}, false, err
	}
	return store.AgentSettings{Enabled: row.AgentAccessEnabled, DisabledTools: row.AgentDisabledTools, Version: row.AgentSettingsVersion}, true, nil
}
