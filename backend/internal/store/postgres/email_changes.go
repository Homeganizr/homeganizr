package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// EmailChangeRepository stores the changes of email that wait for their link.
type EmailChangeRepository struct{}

func NewEmailChangeRepository() *EmailChangeRepository { return &EmailChangeRepository{} }

func (r *EmailChangeRepository) Put(ctx context.Context, c store.EmailChange, tokenHash []byte, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.PutEmailChange(ctx, gen.PutEmailChangeParams{
		MemberID: c.MemberID, TokenHash: tokenHash, Email: c.Email, CreatedAt: at, ExpiresAt: c.ExpiresAt,
	})
}

func (r *EmailChangeRepository) Get(ctx context.Context, memberID uuid.UUID) (store.EmailChange, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.EmailChange{}, err
	}
	row, err := q.GetEmailChange(ctx, memberID)
	return store.EmailChange(row), notFound(err)
}

func (r *EmailChangeRepository) FindByToken(ctx context.Context, tokenHash []byte) (store.EmailChange, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.EmailChange{}, err
	}
	row, err := q.GetEmailChangeByToken(ctx, tokenHash)
	return store.EmailChange(row), notFound(err)
}

func (r *EmailChangeRepository) Use(ctx context.Context, memberID uuid.UUID, tokenHash []byte) (store.EmailChange, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.EmailChange{}, err
	}
	row, err := q.UseEmailChange(ctx, gen.UseEmailChangeParams{MemberID: memberID, TokenHash: tokenHash})
	return store.EmailChange(row), notFound(err)
}

func (r *EmailChangeRepository) Delete(ctx context.Context, memberID uuid.UUID) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.DeleteEmailChange(ctx, memberID)
	return n > 0, err
}

func (r *EmailChangeRepository) DeleteExpired(ctx context.Context, now time.Time, limit int) (int64, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredEmailChanges(ctx, gen.DeleteExpiredEmailChangesParams{Now: now, Most: clampInt32(limit)})
}
