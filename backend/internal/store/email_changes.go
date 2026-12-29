package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// EmailChange is a change of email a member asked for, which waits for the
// link sent to the new address. Only the hash of the link's token is kept.
type EmailChange struct {
	MemberID  uuid.UUID
	Email     string // the new address, in its stored form
	ExpiresAt time.Time
}

// EmailChangeRepository stores the waiting changes of email, one for each
// member at most, each found by the member or by the SHA-256 of its token; the
// token itself never reaches storage. A write holds the member's row first
// (MemberRepository.HoldExclusive).
type EmailChangeRepository interface {
	// Put stores the member's change in place of their earlier one, whose
	// link stops working.
	Put(ctx context.Context, c EmailChange, tokenHash []byte, at time.Time) error
	// Get returns the member's change, run out or not, or ErrNotFound.
	Get(ctx context.Context, memberID uuid.UUID) (EmailChange, error)
	// FindByToken returns the change with this link, run out or not, or
	// ErrNotFound.
	FindByToken(ctx context.Context, tokenHash []byte) (EmailChange, error)
	// Use deletes the member's change with this link and returns it, or
	// ErrNotFound. A link is used once: the caller refuses, and rolls back,
	// when it has run out.
	Use(ctx context.Context, memberID uuid.UUID, tokenHash []byte) (EmailChange, error)
	// Delete deletes the member's change, and says whether there was one.
	Delete(ctx context.Context, memberID uuid.UUID) (bool, error)
	// DeleteExpired deletes at most limit changes that have run out at now,
	// passing over any that another transaction holds, and says how many.
	DeleteExpired(ctx context.Context, now time.Time, limit int) (int64, error)
}
