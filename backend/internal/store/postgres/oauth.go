package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// AgentConnectionRepository stores what waits for a member's approval, and the
// connections of assistants.
type AgentConnectionRepository struct{}

func NewAgentConnectionRepository() *AgentConnectionRepository { return &AgentConnectionRepository{} }

func (r *AgentConnectionRepository) CreateApproval(ctx context.Context, a store.NewOAuthApproval) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.CreateOAuthApproval(ctx, gen.CreateOAuthApprovalParams(a))
}

func (r *AgentConnectionRepository) GetApproval(ctx context.Context, proofHash, cookieHash []byte) (store.OAuthApproval, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.OAuthApproval{}, err
	}
	row, err := q.GetOAuthApproval(ctx, gen.GetOAuthApprovalParams{ProofHash: proofHash, CookieHash: cookieHash})
	return store.OAuthApproval(row), notFound(err)
}

func (r *AgentConnectionRepository) NameClient(ctx context.Context, proofHash []byte, name string, site *string) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.NameOAuthApproval(ctx, gen.NameOAuthApprovalParams{ProofHash: proofHash, ClientName: name, ClientSite: site}))
}

func (r *AgentConnectionRepository) Approve(ctx context.Context, proofHash []byte, access string, codeHash []byte, codeExpiresAt time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.ApproveOAuthApproval(ctx, gen.ApproveOAuthApprovalParams{
		ProofHash: proofHash, Access: access, CodeHash: codeHash, CodeExpiresAt: codeExpiresAt,
	}))
}

func (r *AgentConnectionRepository) Refuse(ctx context.Context, proofHash []byte) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.DeleteOAuthApproval(ctx, proofHash))
}

func (r *AgentConnectionRepository) GetByCode(ctx context.Context, codeHash []byte) (store.OAuthApproval, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.OAuthApproval{}, err
	}
	row, err := q.GetOAuthApprovalByCode(ctx, codeHash)
	return store.OAuthApproval(row), notFound(err)
}

func (r *AgentConnectionRepository) UseCode(ctx context.Context, codeHash []byte, connectionID uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.UseOAuthCode(ctx, gen.UseOAuthCodeParams{CodeHash: codeHash, ConnectionID: connectionID}))
}

func (r *AgentConnectionRepository) DropApprovals(ctx context.Context, memberID uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.DeleteOAuthApprovalsOfMember(ctx, memberID)
}

func (r *AgentConnectionRepository) DeleteExpiredApprovals(ctx context.Context, now time.Time, limit int) (int64, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredOAuthApprovals(ctx, gen.DeleteExpiredOAuthApprovalsParams{Now: now, Most: clampInt32(limit)})
}

func (r *AgentConnectionRepository) CountActive(ctx context.Context, memberID uuid.UUID, now time.Time) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountActiveOAuthConnections(ctx, gen.CountActiveOAuthConnectionsParams{MemberID: memberID, Now: now})
	return int(n), err
}

func (r *AgentConnectionRepository) CountCreatedSince(ctx context.Context, memberID uuid.UUID, since time.Time) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountRecentOAuthConnections(ctx, gen.CountRecentOAuthConnectionsParams{MemberID: memberID, Since: since})
	return int(n), err
}

func (r *AgentConnectionRepository) CreateConnection(ctx context.Context, c store.NewOAuthConnection) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.CreateOAuthConnection(ctx, gen.CreateOAuthConnectionParams(c))
}

func (r *AgentConnectionRepository) ListConnections(ctx context.Context, memberID uuid.UUID, now time.Time, limit int) ([]store.OAuthConnection, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListOAuthConnections(ctx, gen.ListOAuthConnectionsParams{MemberID: memberID, Now: now, MaxRows: clampInt32(limit)})
	if err != nil {
		return nil, err
	}
	out := make([]store.OAuthConnection, len(rows))
	for i, row := range rows {
		out[i] = store.OAuthConnection(row)
	}
	return out, nil
}

func (r *AgentConnectionRepository) Owns(ctx context.Context, memberID, id uuid.UUID) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	return q.OwnsOAuthConnection(ctx, gen.OwnsOAuthConnectionParams{MemberID: memberID, ID: id})
}

func (r *AgentConnectionRepository) End(ctx context.Context, memberID, id uuid.UUID, at time.Time) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.EndOAuthConnection(ctx, gen.EndOAuthConnectionParams{MemberID: memberID, ID: id, At: at})
	return n > 0, err
}

func (r *AgentConnectionRepository) GetByFamily(ctx context.Context, familyHash []byte) (store.OAuthRefresh, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.OAuthRefresh{}, err
	}
	row, err := q.GetOAuthConnectionByFamily(ctx, familyHash)
	return store.OAuthRefresh(row), notFound(err)
}

func (r *AgentConnectionRepository) Rotate(ctx context.Context, rotation store.OAuthRotation) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.RotateOAuthTokens(ctx, gen.RotateOAuthTokensParams{
		ID: rotation.ID, UsedRefreshHash: rotation.UsedRefreshHash, RotationSalt: rotation.RotationSalt, RotatedAt: rotation.RotatedAt,
		RefreshHash: rotation.RefreshHash, RefreshExpiresAt: rotation.RefreshExpiresAt,
		AccessHash: rotation.AccessHash, AccessExpiresAt: rotation.AccessExpiresAt,
	}))
}

func (r *AgentConnectionRepository) GetByAccess(ctx context.Context, accessHash []byte) (store.OAuthGrant, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.OAuthGrant{}, err
	}
	row, err := q.GetOAuthConnectionByAccess(ctx, accessHash)
	return store.OAuthGrant(row), notFound(err)
}

func (r *AgentConnectionRepository) Touch(ctx context.Context, id uuid.UUID, at, usedBefore time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.TouchOAuthConnection(ctx, gen.TouchOAuthConnectionParams{ID: id, At: at, UsedBefore: usedBefore})
}
