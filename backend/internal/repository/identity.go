package repository

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Deployment-level identity: what is looked up before a household is known.
// Each method says which transaction it works in, and fails in any other:
//   - an identity transaction, for the lookups made before a household is
//     known. A credential or a session is visible there only when the
//     context presents its email or its token hash (lookup.WithEmail,
//     lookup.WithSession);
//   - a household transaction, for what a household does with its own
//     credentials and sessions: create them, read a member's email, sign a
//     device out. Like every household query, it names the transaction's
//     household itself.

// Credential is how a member signs in.
type Credential struct {
	MemberID     uuid.UUID
	HouseholdID  uuid.UUID
	Email        string // normalised: trimmed, lower-cased
	PasswordHash string // argon2id, encoded with its parameters
}

// CredentialRepository stores credentials.
type CredentialRepository interface {
	// Create stores the credential of a member of the transaction's
	// household (household transaction; c.HouseholdID is ignored). It returns
	// ErrEmailInUse when the email belongs to a member already.
	Create(ctx context.Context, c Credential, at time.Time) error
	// FindByEmail looks up a normalised email (identity transaction
	// presenting that email); ErrNotFound when no member has it.
	FindByEmail(ctx context.Context, email string) (Credential, error)
	// GetByMember reads the credential of a member of the transaction's
	// household (household transaction); ErrNotFound for anyone else.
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
	// Create starts a session for a member of the transaction's household
	// (household transaction; s.HouseholdID is ignored).
	Create(ctx context.Context, s Session) error
	// Get returns the session with the hash (identity transaction presenting
	// it), or ErrNotFound. An expired session is returned: the caller
	// decides.
	Get(ctx context.Context, tokenHash []byte) (Session, error)
	// Touch pushes back the end of the session with the hash (identity
	// transaction presenting it); ErrNotFound when it is gone.
	Touch(ctx context.Context, tokenHash []byte, lastUsedAt, expiresAt time.Time) error
	// Delete deletes the session with the hash (identity transaction
	// presenting it), and reports whether there was one.
	Delete(ctx context.Context, tokenHash []byte) (bool, error)
	// End deletes the session with the hash if it belongs to the
	// transaction's household (household transaction), and reports whether
	// there was one: a device signs out.
	End(ctx context.Context, tokenHash []byte) (bool, error)
	// DeleteExpired deletes every session that ended at or before now
	// (identity transaction), without seeing any, and says how many.
	DeleteExpired(ctx context.Context, now time.Time) (int64, error)
}

// Throttle counts the wrong sign-in tries of one key (an email with a
// network address, a network address, or an email; hashed).
type Throttle struct {
	Key           []byte
	Failures      int
	Level         int
	BlockedUntil  *time.Time
	LastFailureAt *time.Time
	// CountingSince is when the current count of Failures started.
	CountingSince *time.Time
}

// ThrottleRepository stores sign-in throttles (identity transaction).
type ThrottleRepository interface {
	// Lock returns the key's throttle, locked until the transaction ends. A
	// key without one gets a fresh row, created and locked in the same step,
	// which disappears with the transaction if it rolls back.
	Lock(ctx context.Context, key []byte) (Throttle, error)
	Save(ctx context.Context, t Throttle, at time.Time) error
	// DeleteStale removes throttles untouched since before and not paused at
	// now.
	DeleteStale(ctx context.Context, before, now time.Time) (int64, error)
}

// RateWindow is the state of a fixed-window counter after a hit.
type RateWindow struct {
	Start time.Time
	Hits  int
}

// RateLimitRepository stores fixed-window request counters (identity
// transaction).
type RateLimitRepository interface {
	// Hit counts one request for key in the window that started within
	// window of now (a new one when that is over) and returns it.
	Hit(ctx context.Context, key []byte, now time.Time, window time.Duration) (RateWindow, error)
	DeleteStale(ctx context.Context, before time.Time) (int64, error)
}
