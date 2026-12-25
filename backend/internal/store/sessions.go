package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Session is a signed-in device. Only the hash of its secret value is kept.
type Session struct {
	TokenHash  []byte
	MemberID   uuid.UUID
	DeviceID   uuid.UUID
	CreatedAt  time.Time
	LastUsedAt time.Time
	ExpiresAt  time.Time
}

// SessionMember is what identifying a request needs of the session's member.
type SessionMember struct {
	Language   string // a Language of the API contract
	TimeFormat string // as Member.TimeFormat
}

// IdentifiedSession is a session with its member; Member is nil when the
// member has been removed.
type IdentifiedSession struct {
	Session
	Member *SessionMember
}

// SessionRepository stores sessions. A session that ends is deleted.
type SessionRepository interface {
	Create(ctx context.Context, s Session) error
	// Get returns the session, or ErrNotFound. An expired session, or one past
	// its absolute end, is returned: the caller decides.
	Get(ctx context.Context, tokenHash []byte) (Session, error)
	// GetWithMember is Get with the session's member, in one statement.
	GetWithMember(ctx context.Context, tokenHash []byte) (IdentifiedSession, error)
	// Touch pushes back the end of the session; ErrNotFound when it is gone.
	// The end written is expiresAt or maxLife after the session's start,
	// whichever is earlier: the database itself keeps a renewal inside the
	// absolute end, whatever the caller passes.
	Touch(ctx context.Context, tokenHash []byte, lastUsedAt, expiresAt time.Time, maxLife time.Duration) error
	// Delete reports whether there was one.
	Delete(ctx context.Context, tokenHash []byte) (bool, error)
	// DeleteAllOf deletes every session of the member and says which.
	DeleteAllOf(ctx context.Context, memberID uuid.UUID) ([]EndedSession, error)
	// DeleteExpired deletes at most limit sessions that have ended at now,
	// passing over any that another transaction holds, and says how many.
	DeleteExpired(ctx context.Context, now time.Time, limit int) (int64, error)
}
