package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Agent access: the household's limits and the members' personal access
// tokens (00012).

// The access a token gives (the contract's AgentAccess).
const (
	AgentAccessRead      = "read"
	AgentAccessReadWrite = "read_write"
)

// AgentSettings are the household's limits on agents.
type AgentSettings struct {
	// Enabled reports whether agents may use the household at all.
	Enabled bool
	// DisabledTools are the tools the household switches off, by name.
	DisabledTools []string
	// Version grows with every change to the two above and never goes back.
	Version int64
}

// AgentSettingsChange is a change to the household's limits. A nil Enabled
// keeps its value; the tools in SwitchOff are switched off and those in
// SwitchOn back on, and every other tool keeps its state. A name in both is
// the caller's to refuse.
type AgentSettingsChange struct {
	Enabled   *bool
	SwitchOff []string
	SwitchOn  []string
}

// AgentToken is one of a member's tokens, as the member's own list shows it.
// Only the hash of its secret is stored, and it is never read back.
type AgentToken struct {
	ID       uuid.UUID
	MemberID uuid.UUID
	Name     string
	Access   string // AgentAccessRead or AgentAccessReadWrite
	// Tools are the tools it was given, by name.
	Tools      []string
	CreatedAt  time.Time
	ExpiresAt  time.Time
	LastUsedAt *time.Time
	RevokedAt  *time.Time
}

// NewAgentToken is a token to create for a member of the transaction's
// household.
type NewAgentToken struct {
	ID        uuid.UUID
	MemberID  uuid.UUID
	TokenHash []byte // SHA-256 of the secret
	Name      string
	Access    string
	Tools     []string
	CreatedAt time.Time
	ExpiresAt time.Time
}

// AgentTokenGrant is what a token presented to the agent endpoint gives:
// whose it is and what it may do. Whether it still works is the caller's to
// decide (RevokedAt, ExpiresAt).
type AgentTokenGrant struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	MemberID    uuid.UUID
	Access      string
	Tools       []string
	ExpiresAt   time.Time
	LastUsedAt  *time.Time
	RevokedAt   *time.Time
}

// AgentTokenRepository stores access tokens. Each method says which
// transaction it works in, and fails in any other.
type AgentTokenRepository interface {
	// LockOwner holds the member's row until the transaction ends, before
	// their active tokens are counted, so that two creations for one member
	// take turns (household transaction). A removal under way is waited for;
	// once it has happened, or for a member of another household, it returns
	// ErrNotFound.
	LockOwner(ctx context.Context, memberID uuid.UUID) error
	// CountActive counts the member's tokens that are neither revoked nor
	// expired at now (household transaction).
	CountActive(ctx context.Context, memberID uuid.UUID, now time.Time) (int, error)
	// CountCreatedSince counts the tokens the member created at or after
	// since, revoked or expired ones included (household transaction).
	CountCreatedSince(ctx context.Context, memberID uuid.UUID, since time.Time) (int, error)
	// Create stores a token (household transaction).
	Create(ctx context.Context, t NewAgentToken) error
	// List returns at most limit of the member's tokens: those that work at
	// now, the newest first, then those that stopped working at or after
	// listedSince, the most recently ended first (household transaction).
	List(ctx context.Context, memberID uuid.UUID, now, listedSince time.Time, limit int) ([]AgentToken, error)
	// Get returns one token of the member, locked until the transaction ends,
	// or ErrNotFound, also for a token of another member or household
	// (household transaction).
	Get(ctx context.Context, memberID, id uuid.UUID) (AgentToken, error)
	// Revoke marks the member's token revoked at at, by them, and reports
	// whether it was not revoked before (household transaction).
	Revoke(ctx context.Context, memberID, id uuid.UUID, at time.Time) (bool, error)
	// Touch records that the token was used at at, unless a use at or after
	// usedBefore is recorded already (household transaction).
	Touch(ctx context.Context, id uuid.UUID, at, usedBefore time.Time) error
	// GetByHash returns the token whose secret hashes to tokenHash (identity
	// transaction presenting it, lookup.WithAgentToken), or ErrNotFound.
	GetByHash(ctx context.Context, tokenHash []byte) (AgentTokenGrant, error)
}
