package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Credential is how a member signs in.
type Credential struct {
	MemberID     uuid.UUID
	Email        string // normalised: trimmed, lower-cased
	PasswordHash string // argon2id, encoded with its parameters
}

// CredentialRepository stores credentials. That of a removed member is never
// returned nor changed.
type CredentialRepository interface {
	// Create returns ErrEmailInUse when the email belongs to a member already.
	Create(ctx context.Context, c Credential, at time.Time) error
	// FindByEmail looks up a normalised email; ErrNotFound when no member has
	// it.
	FindByEmail(ctx context.Context, email string) (Credential, error)
	GetByMember(ctx context.Context, memberID uuid.UUID) (Credential, error)
	// HoldVerifier holds the member's credential until the transaction ends,
	// against a change of password, and checks that its verifier is still
	// passwordHash. ErrNotFound when the credential is gone or its password
	// was changed since passwordHash was read. A change under way is waited
	// for.
	HoldVerifier(ctx context.Context, memberID uuid.UUID, passwordHash string) error
	SetPassword(ctx context.Context, memberID uuid.UUID, passwordHash string, at time.Time) error
	// SetEmail makes email, in its stored form, the one the member signs in
	// with. ErrEmailInUse when it belongs to another member: the transaction
	// is then over.
	SetEmail(ctx context.Context, memberID uuid.UUID, email string, at time.Time) error
}
