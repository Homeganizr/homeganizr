package postgres

import (
	"context"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// PendingConfirmationRepository stores signup attempts.
type PendingConfirmationRepository struct{}

func NewPendingConfirmationRepository() *PendingConfirmationRepository {
	return &PendingConfirmationRepository{}
}

func (r *PendingConfirmationRepository) Create(ctx context.Context, tokenHash []byte, details store.PendingConfirmationDetails) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	return q.CreatePendingConfirmation(ctx, gen.CreatePendingConfirmationParams{
		TokenHash: tokenHash, Email: details.Email, Name: details.Name, PasswordHash: details.PasswordHash,
		Language: details.Language, TimeZone: details.TimeZone,
	})
}

func (r *PendingConfirmationRepository) Get(ctx context.Context, tokenHash []byte) (store.PendingConfirmation, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return store.PendingConfirmation{}, err
	}
	row, err := q.GetPendingConfirmation(ctx, tokenHash)
	if err != nil {
		return store.PendingConfirmation{}, notFound(err)
	}
	return store.PendingConfirmation{
		PendingConfirmationDetails: store.PendingConfirmationDetails{
			Email: row.Email, Name: row.Name, PasswordHash: row.PasswordHash, Language: row.Language, TimeZone: row.TimeZone,
		},
		CreatedAt: row.CreatedAt, ExpiresAt: row.ExpiresAt,
	}, nil
}

func (r *PendingConfirmationRepository) Claim(ctx context.Context, tokenHash []byte) error {
	tx, err := confirmationTx(ctx)
	if err != nil {
		return err
	}
	unexpired, err := gen.New(tx).ClaimPendingConfirmation(ctx, tokenHash)
	if err != nil {
		return notFound(err)
	}
	if !unexpired {
		return store.ErrNotFound
	}
	return nil
}

func (r *PendingConfirmationRepository) DeleteExpired(ctx context.Context) (int64, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredPendingConfirmations(ctx)
}
