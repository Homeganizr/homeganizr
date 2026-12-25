package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// SessionRepository stores sessions.
type SessionRepository struct{}

func NewSessionRepository() *SessionRepository { return &SessionRepository{} }

func (r *SessionRepository) Create(ctx context.Context, s store.Session) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.CreateSession(ctx, gen.CreateSessionParams(s))
}

func (r *SessionRepository) Get(ctx context.Context, tokenHash []byte) (store.Session, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Session{}, err
	}
	s, err := q.GetSession(ctx, tokenHash)
	return store.Session(s), notFound(err)
}

func (r *SessionRepository) GetWithMember(ctx context.Context, tokenHash []byte) (store.IdentifiedSession, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.IdentifiedSession{}, err
	}
	row, err := q.GetSessionWithMember(ctx, tokenHash)
	if err != nil {
		return store.IdentifiedSession{}, notFound(err)
	}
	out := store.IdentifiedSession{Session: store.Session{
		TokenHash: row.TokenHash, MemberID: row.MemberID, DeviceID: row.DeviceID,
		CreatedAt: row.CreatedAt, LastUsedAt: row.LastUsedAt, ExpiresAt: row.ExpiresAt,
	}}
	// A current member always has a language.
	if row.Language != nil {
		out.Member = &store.SessionMember{Language: *row.Language}
		if row.TimeFormat != nil {
			out.Member.TimeFormat = *row.TimeFormat
		}
	}
	return out, nil
}

func (r *SessionRepository) Touch(ctx context.Context, tokenHash []byte, lastUsedAt, expiresAt time.Time, maxLife time.Duration) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.TouchSession(ctx, gen.TouchSessionParams{
		TokenHash: tokenHash, LastUsedAt: lastUsedAt, ExpiresAt: expiresAt, MaxLifeSeconds: maxLife.Seconds(),
	}))
}

func (r *SessionRepository) Delete(ctx context.Context, tokenHash []byte) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.DeleteSession(ctx, tokenHash)
	return n > 0, err
}

func (r *SessionRepository) DeleteAllOf(ctx context.Context, memberID uuid.UUID) ([]store.EndedSession, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.DeleteSessionsOfMember(ctx, memberID)
	if err != nil {
		return nil, err
	}
	out := make([]store.EndedSession, len(rows))
	for i, row := range rows {
		out[i] = store.EndedSession(row)
	}
	return out, nil
}

func (r *SessionRepository) DeleteExpired(ctx context.Context, now time.Time, limit int) (int64, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredSessions(ctx, gen.DeleteExpiredSessionsParams{Now: now, Most: clampInt32(limit)})
}
