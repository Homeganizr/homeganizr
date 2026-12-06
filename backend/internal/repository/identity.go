package repository

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Deployment-level identity: what is looked up before a household is known.
// These repositories work inside the identity transaction (or inside a
// household transaction, when a household is created with its first
// member), and fail outside any transaction.

// Credential is how a member signs in.
type Credential struct {
	MemberID     uuid.UUID
	HouseholdID  uuid.UUID
	Email        string // normalised: trimmed, lower-cased
	PasswordHash string // argon2id, encoded with its parameters
}

// CredentialRepository stores credentials.
type CredentialRepository interface {
	// Create returns ErrEmailInUse when the email belongs to a member already.
	Create(ctx context.Context, c Credential, at time.Time) error
	// FindByEmail compares without regard to case; ErrNotFound when no
	// member has the email.
	FindByEmail(ctx context.Context, email string) (Credential, error)
	GetByMember(ctx context.Context, memberID uuid.UUID) (Credential, error)
}

// Session is a signed-in device. Only the hash of its secret value is kept.
type Session struct {
	TokenHash   []byte
	MemberID    uuid.UUID
	HouseholdID uuid.UUID
	CreatedAt   time.Time
	LastUsedAt  time.Time
	ExpiresAt   time.Time
}

// SessionRepository stores sessions.
type SessionRepository interface {
	Create(ctx context.Context, s Session) error
	// Get returns ErrNotFound when no session has the hash. An expired
	// session is returned: the caller decides.
	Get(ctx context.Context, tokenHash []byte) (Session, error)
	Touch(ctx context.Context, tokenHash []byte, lastUsedAt, expiresAt time.Time) error
	// Delete reports whether a session was deleted.
	Delete(ctx context.Context, tokenHash []byte) (bool, error)
	DeleteExpired(ctx context.Context, now time.Time) (int64, error)
}

// Throttle counts the wrong sign-in tries of one key (an email or a network
// address, hashed).
type Throttle struct {
	Key           []byte
	Failures      int
	Level         int
	BlockedUntil  *time.Time
	LastFailureAt *time.Time
}

// ThrottleRepository stores sign-in throttles.
type ThrottleRepository interface {
	// Lock returns the key's throttle, a fresh one if it has none, locked
	// until the transaction ends.
	Lock(ctx context.Context, key []byte) (Throttle, error)
	Save(ctx context.Context, t Throttle, at time.Time) error
	// DeleteStale removes throttles untouched since before and not blocked
	// past it.
	DeleteStale(ctx context.Context, before time.Time) (int64, error)
}

// RateWindow is the state of a fixed-window counter after a hit.
type RateWindow struct {
	Start time.Time
	Hits  int
}

// RateLimitRepository stores fixed-window request counters.
type RateLimitRepository interface {
	// Hit counts one request for key in the window that started within
	// window of now (a new one when that is over) and returns it.
	Hit(ctx context.Context, key []byte, now time.Time, window time.Duration) (RateWindow, error)
	DeleteStale(ctx context.Context, before time.Time) (int64, error)
}
