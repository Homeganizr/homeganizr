package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// The identity repositories take their queries from the transaction in the
// context: the identity transaction (IdentityTransactor.Do) for the lookups
// made before a household is known, and the household transaction
// (Transactor.Do) for what a household does with its own credentials and
// sessions. Each method refuses the other kind (store/identity.go).

// CredentialRepository stores credentials.
type CredentialRepository struct{}

func NewCredentialRepository() *CredentialRepository { return &CredentialRepository{} }

// credentialsEmailKey is the unique constraint on email.
const credentialsEmailKey = "credentials_email_key"

func (r *CredentialRepository) Create(ctx context.Context, c store.Credential, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	err = q.CreateCredential(ctx, gen.CreateCredentialParams{
		MemberID: c.MemberID, HouseholdID: household, Email: c.Email, PasswordHash: &c.PasswordHash, CreatedAt: at,
	})
	if uniqueViolation(err, credentialsEmailKey) {
		return store.ErrEmailInUse
	}
	return err
}

func (r *CredentialRepository) FindByEmail(ctx context.Context, email string) (store.Credential, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return store.Credential{}, err
	}
	c, err := q.GetCredentialByEmail(ctx, email)
	if err != nil {
		return store.Credential{}, notFound(err)
	}
	if c.PasswordHash == nil {
		return store.Credential{}, store.ErrNotFound
	}
	return store.Credential{MemberID: c.MemberID, HouseholdID: c.HouseholdID, Email: c.Email, PasswordHash: *c.PasswordHash}, nil
}

func (r *CredentialRepository) GetByMember(ctx context.Context, memberID uuid.UUID) (store.Credential, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Credential{}, err
	}
	c, err := q.GetCredentialByMember(ctx, gen.GetCredentialByMemberParams{HouseholdID: household, MemberID: memberID})
	if err != nil {
		return store.Credential{}, notFound(err)
	}
	if c.PasswordHash == nil {
		return store.Credential{}, store.ErrNotFound
	}
	return store.Credential{MemberID: c.MemberID, HouseholdID: c.HouseholdID, Email: c.Email, PasswordHash: *c.PasswordHash}, nil
}

func (r *CredentialRepository) HoldVerifier(ctx context.Context, memberID uuid.UUID, passwordHash string) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	held, err := q.HoldCredentialVerifier(ctx, gen.HoldCredentialVerifierParams{
		HouseholdID: household, MemberID: memberID, PasswordHash: passwordHash,
	})
	if err != nil {
		return err
	}
	if !held {
		return store.ErrNotFound
	}
	return nil
}

// SessionRepository stores sessions.
type SessionRepository struct{}

func NewSessionRepository() *SessionRepository { return &SessionRepository{} }

func (r *SessionRepository) Create(ctx context.Context, s store.Session) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	var device *uuid.UUID
	if s.DeviceID != uuid.Nil {
		device = &s.DeviceID
	}
	return q.CreateSession(ctx, gen.CreateSessionParams{
		TokenHash: s.TokenHash, MemberID: s.MemberID, HouseholdID: household, DeviceID: device,
		CreatedAt: s.CreatedAt, LastUsedAt: s.LastUsedAt, ExpiresAt: s.ExpiresAt,
	})
}

func (r *SessionRepository) Get(ctx context.Context, tokenHash []byte) (store.Session, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return store.Session{}, err
	}
	s, err := q.GetSession(ctx, tokenHash)
	if err != nil {
		return store.Session{}, notFound(err)
	}
	return store.Session{
		TokenHash: s.TokenHash, MemberID: s.MemberID, HouseholdID: s.HouseholdID,
		CreatedAt: s.CreatedAt, LastUsedAt: s.LastUsedAt, ExpiresAt: s.ExpiresAt,
	}, nil
}

func (r *SessionRepository) Find(ctx context.Context, tokenHash []byte) (store.Session, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Session{}, err
	}
	s, err := q.FindSession(ctx, gen.FindSessionParams{HouseholdID: household, TokenHash: tokenHash})
	if err != nil {
		return store.Session{}, notFound(err)
	}
	out := store.Session{
		TokenHash: s.TokenHash, MemberID: s.MemberID, HouseholdID: s.HouseholdID,
		CreatedAt: s.CreatedAt, LastUsedAt: s.LastUsedAt, ExpiresAt: s.ExpiresAt,
	}
	if s.DeviceID != nil {
		out.DeviceID = *s.DeviceID
	}
	return out, nil
}

func (r *SessionRepository) EndAllOf(ctx context.Context, memberID uuid.UUID) ([]store.EndedSession, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.DeleteSessionsOfMember(ctx, gen.DeleteSessionsOfMemberParams{HouseholdID: household, MemberID: memberID})
	if err != nil {
		return nil, err
	}
	out := make([]store.EndedSession, 0, len(rows))
	for _, row := range rows {
		out = append(out, store.EndedSession{TokenHash: row.TokenHash, MemberID: row.MemberID})
	}
	return out, nil
}

func (r *SessionRepository) Touch(ctx context.Context, tokenHash []byte, lastUsedAt, expiresAt time.Time, maxLife time.Duration) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	n, err := q.TouchSession(ctx, gen.TouchSessionParams{
		TokenHash: tokenHash, LastUsedAt: lastUsedAt, ExpiresAt: expiresAt, MaxLifeSeconds: maxLife.Seconds(),
	})
	if err == nil && n == 0 {
		// Ended between the read and the renewal (signed out on the device).
		return store.ErrNotFound
	}
	return err
}

func (r *SessionRepository) Delete(ctx context.Context, tokenHash []byte) (bool, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.DeleteSession(ctx, tokenHash)
	return n > 0, err
}

func (r *SessionRepository) End(ctx context.Context, tokenHash []byte) (bool, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.EndSession(ctx, gen.EndSessionParams{HouseholdID: household, TokenHash: tokenHash})
	return n > 0, err
}

func (r *SessionRepository) DeleteExpired(ctx context.Context) (int64, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredSessions(ctx)
}

// clampInt32 keeps a counter within the column's range.
func clampInt32(n int) int32 {
	return int32(max(0, min(n, 1<<31-1))) //nolint:gosec // clamped to the int32 range just above
}
