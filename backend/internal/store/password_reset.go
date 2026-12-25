package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// PasswordReset is a link to choose a new password, handed to the mail
// server for one member. Only the hash of its token is kept.
type PasswordReset struct {
	MemberID  uuid.UUID
	ExpiresAt time.Time
}

// PasswordResetRepository stores password reset links, each under the SHA-256
// of its token; the token itself never reaches storage. A change to a
// member's links holds the member's row first (MemberRepository).
type PasswordResetRepository interface {
	Create(ctx context.Context, r PasswordReset, tokenHash []byte, at time.Time) error
	// Get returns the link, run out or not, or ErrNotFound.
	Get(ctx context.Context, tokenHash []byte) (PasswordReset, error)
	// Use deletes the member's link and returns when it runs out, or
	// ErrNotFound. A link is used once: the caller refuses, and rolls back,
	// when it has run out.
	Use(ctx context.Context, memberID uuid.UUID, tokenHash []byte) (expiresAt time.Time, err error)
	// Delete deletes the link. A link already gone is no error.
	Delete(ctx context.Context, tokenHash []byte) error
	DeleteAllOf(ctx context.Context, memberID uuid.UUID) error
	// DeleteEarlier deletes the links created before this one for the same
	// member; a newer link stays. Nothing when this one is gone.
	DeleteEarlier(ctx context.Context, tokenHash []byte) error
	// DeleteExpired deletes at most limit links that have run out at now,
	// passing over any that another transaction holds, and says how many.
	DeleteExpired(ctx context.Context, now time.Time, limit int) (int64, error)
}
