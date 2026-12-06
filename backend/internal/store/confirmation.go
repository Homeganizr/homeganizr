package store

import (
	"context"
	"time"
)

// PendingConfirmationDetails are the validated signup values for one attempt.
type PendingConfirmationDetails struct {
	Email        string
	Name         string
	PasswordHash string
	Language     string
	TimeZone     string
}

// PendingConfirmation is a signup attempt awaiting email and password proof.
type PendingConfirmation struct {
	PendingConfirmationDetails
	CreatedAt time.Time
	ExpiresAt time.Time
}

// PendingConfirmationRepository stores signup attempts independently of credentials.
// The token hash passed to its methods is the SHA-256 of the emailed token.
type PendingConfirmationRepository interface {
	// Create runs in an identity transaction presenting the email and hash.
	// PostgreSQL sets creation time and a 24-hour expiry.
	Create(ctx context.Context, tokenHash []byte, details PendingConfirmationDetails) error
	// Get runs in an identity transaction presenting the hash, without
	// locking the row. A missing or expired attempt returns ErrNotFound.
	Get(ctx context.Context, tokenHash []byte) (PendingConfirmation, error)
	// Claim deletes the unexpired row in the confirmation-scoped household
	// transaction. Propagate any error to roll back the household creation.
	// A missing, expired or already consumed attempt returns ErrNotFound.
	Claim(ctx context.Context, tokenHash []byte) error
	// DeleteExpired runs in an identity transaction and returns the size
	// of one batch (at most 1000 rows).
	DeleteExpired(ctx context.Context) (int64, error)
}
