package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Assistants connected with OAuth: what waits for a member's approval, and the
// connections. Of every secret only the SHA-256 is stored.

// NewOAuthApproval is what a member who signed in on the approval page was
// asked. Of the two values the browser holds, only the hashes.
type NewOAuthApproval struct {
	ProofHash, CookieHash []byte
	MemberID              uuid.UUID
	ClientID              string
	ReturnTo              string
	State                 string
	CodeChallenge         string
	Asked                 string // AgentAccessRead or AgentAccessReadWrite
	CreatedAt, ExpiresAt  time.Time
}

// OAuthApproval is one that is stored. Whether it still counts is the caller's
// to decide (ExpiresAt, CodeExpiresAt, ConnectionID).
type OAuthApproval struct {
	ProofHash []byte
	MemberID  uuid.UUID
	ClientID  string
	// ClientName is nil until the server knows who the assistant says it is.
	ClientName    *string
	ClientSite    *string
	ReturnTo      string
	State         string
	CodeChallenge string
	Asked         string
	ExpiresAt     time.Time
	// Access and CodeExpiresAt are set once the member approved, and
	// ConnectionID once the code was exchanged.
	Access        *string
	CodeExpiresAt *time.Time
	ConnectionID  *uuid.UUID
}

// NewOAuthConnection is a connection to create.
type NewOAuthConnection struct {
	ID               uuid.UUID
	MemberID         uuid.UUID
	ClientID         string
	ClientName       string
	ClientSite       *string
	Access           string
	Tools            []string
	FamilyHash       []byte
	RefreshHash      []byte
	RefreshExpiresAt time.Time
	AccessHash       []byte
	AccessExpiresAt  time.Time
	CreatedAt        time.Time
	ExpiresAt        time.Time
}

// OAuthConnection is one as its member's list shows it.
type OAuthConnection struct {
	ID         uuid.UUID
	MemberID   uuid.UUID
	ClientName string
	ClientSite *string
	Access     string
	CreatedAt  time.Time
	LastUsedAt *time.Time
}

// OAuthRefresh is the connection a refresh token names, for the caller to
// decide whether the token still works.
type OAuthRefresh struct {
	ID               uuid.UUID
	MemberID         uuid.UUID
	ClientID         string
	Access           string
	RefreshHash      []byte
	RefreshExpiresAt time.Time
	// UsedRefreshHash is of the refresh token used last, RotationSalt what the
	// current pair was made from together with it, and RotatedAt when; nil
	// before the first use.
	UsedRefreshHash []byte
	RotationSalt    []byte
	RotatedAt       *time.Time
	AccessExpiresAt time.Time
	ExpiresAt       time.Time
	RevokedAt       *time.Time
}

// OAuthRotation is the next pair of tokens of a connection, given for the
// refresh token that hashes to UsedRefreshHash.
type OAuthRotation struct {
	ID               uuid.UUID
	UsedRefreshHash  []byte
	RotationSalt     []byte
	RotatedAt        time.Time
	RefreshHash      []byte
	RefreshExpiresAt time.Time
	AccessHash       []byte
	AccessExpiresAt  time.Time
}

// OAuthGrant is what an access token presented to the agent endpoint gives.
// Whether it still works is the caller's to decide.
type OAuthGrant struct {
	ID              uuid.UUID
	MemberID        uuid.UUID
	ClientID        string
	Access          string
	Tools           []string
	AccessExpiresAt time.Time
	LastUsedAt      *time.Time
	RevokedAt       *time.Time
}

// AgentConnectionRepository stores approvals and connections. Those of a removed member
// are never returned. A write holds the member's row first
// (MemberRepository.Hold or HoldExclusive), as the member's removal does.
type AgentConnectionRepository interface {
	CreateApproval(ctx context.Context, a NewOAuthApproval) error
	// GetApproval returns the approval that both values belong to, run out or
	// not, or ErrNotFound.
	GetApproval(ctx context.Context, proofHash, cookieHash []byte) (OAuthApproval, error)
	// NameClient writes who the assistant says it is; ErrNotFound when the
	// approval is gone or was given already.
	NameClient(ctx context.Context, proofHash []byte, name string, site *string) error
	// Approve writes the access the member gave and the code for it, in place
	// of an earlier one. ErrNotFound when the approval is gone, the assistant is
	// not known yet, or a code was exchanged already.
	Approve(ctx context.Context, proofHash []byte, access string, codeHash []byte, codeExpiresAt time.Time) error
	// Refuse deletes the approval; ErrNotFound when it is gone, or when its
	// code was exchanged.
	Refuse(ctx context.Context, proofHash []byte) error
	// GetByCode returns the approval a code came from, or ErrNotFound.
	GetByCode(ctx context.Context, codeHash []byte) (OAuthApproval, error)
	// UseCode records what the code was exchanged for; ErrNotFound when it was
	// exchanged already.
	UseCode(ctx context.Context, codeHash []byte, connectionID uuid.UUID) error
	// DropApprovals deletes what waits for the member's approval, and the codes
	// that were not exchanged. An exchanged one stays until it runs out.
	DropApprovals(ctx context.Context, memberID uuid.UUID) error
	// DeleteExpiredApprovals deletes at most limit that have run out at now,
	// passing over any that another transaction holds, and says how many.
	DeleteExpiredApprovals(ctx context.Context, now time.Time, limit int) (int64, error)

	// CountActive counts the member's connections that work at now, and
	// CountCreatedSince those made at or after since, ended ones included.
	CountActive(ctx context.Context, memberID uuid.UUID, now time.Time) (int, error)
	CountCreatedSince(ctx context.Context, memberID uuid.UUID, since time.Time) (int, error)
	CreateConnection(ctx context.Context, c NewOAuthConnection) error
	// ListConnections returns at most limit of the member's connections that
	// work at now, the newest first.
	ListConnections(ctx context.Context, memberID uuid.UUID, now time.Time, limit int) ([]OAuthConnection, error)
	// Owns tells whether the member has the connection, ended or not.
	Owns(ctx context.Context, memberID, id uuid.UUID) (bool, error)
	// End ends the member's connection, and tells whether it had not ended
	// before.
	End(ctx context.Context, memberID, id uuid.UUID, at time.Time) (bool, error)
	// GetByFamily returns the connection whose refresh tokens have the first
	// half that hashes to familyHash, or ErrNotFound.
	GetByFamily(ctx context.Context, familyHash []byte) (OAuthRefresh, error)
	// Rotate writes the next pair; ErrNotFound when the connection has ended or
	// the refresh token is no longer the current one.
	Rotate(ctx context.Context, r OAuthRotation) error
	// GetByAccess returns what an access token gives, or ErrNotFound.
	GetByAccess(ctx context.Context, accessHash []byte) (OAuthGrant, error)
	// Touch records that the connection was used at at, unless a use at or
	// after usedBefore is recorded already.
	Touch(ctx context.Context, id uuid.UUID, at, usedBefore time.Time) error
}
