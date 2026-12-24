package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// PasswordResetRepository stores password reset links.
type PasswordResetRepository struct{}

func NewPasswordResetRepository() *PasswordResetRepository { return &PasswordResetRepository{} }

func (r *PasswordResetRepository) Create(ctx context.Context, p store.PasswordReset, tokenHash []byte, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.CreatePasswordReset(ctx, gen.CreatePasswordResetParams{
		TokenHash: tokenHash, MemberID: p.MemberID, CreatedAt: at, ExpiresAt: p.ExpiresAt,
	})
}

func (r *PasswordResetRepository) Get(ctx context.Context, tokenHash []byte) (store.PasswordReset, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.PasswordReset{}, err
	}
	row, err := q.GetPasswordReset(ctx, tokenHash)
	return store.PasswordReset(row), notFound(err)
}

func (r *PasswordResetRepository) Use(ctx context.Context, memberID uuid.UUID, tokenHash []byte) (time.Time, error) {
	q, err := queries(ctx)
	if err != nil {
		return time.Time{}, err
	}
	expires, err := q.UsePasswordReset(ctx, gen.UsePasswordResetParams{MemberID: memberID, TokenHash: tokenHash})
	return expires, notFound(err)
}

func (r *PasswordResetRepository) Delete(ctx context.Context, tokenHash []byte) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.DeletePasswordReset(ctx, tokenHash)
}

func (r *PasswordResetRepository) DeleteAllOf(ctx context.Context, memberID uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.DeletePasswordResetsOfMember(ctx, memberID)
}

func (r *PasswordResetRepository) DeleteEarlier(ctx context.Context, tokenHash []byte) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.DeleteEarlierPasswordResets(ctx, tokenHash)
}

func (r *PasswordResetRepository) DeleteExpired(ctx context.Context, now time.Time, limit int) (int64, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredPasswordResets(ctx, gen.DeleteExpiredPasswordResetsParams{Now: now, Most: clampInt32(limit)})
}
