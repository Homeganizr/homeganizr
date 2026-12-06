package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/homeganizr/homeganizr/backend/internal/postgres/gen"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

// The identity repositories take their queries from the transaction in the
// context: the identity transaction (IdentityTransactor.Do) for the lookups
// made before a household is known, and the household transaction
// (Transactor.Do) for what a household does with its own credentials and
// sessions. Each method refuses the other kind (repository/identity.go).

// CredentialRepository stores credentials.
type CredentialRepository struct{}

func NewCredentialRepository() *CredentialRepository { return &CredentialRepository{} }

// credentialsEmailKey is the unique constraint on email.
const credentialsEmailKey = "credentials_email_key"

func (r *CredentialRepository) Create(ctx context.Context, c repository.Credential, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	err = q.CreateCredential(ctx, gen.CreateCredentialParams{
		MemberID: c.MemberID, HouseholdID: household, Email: c.Email, PasswordHash: c.PasswordHash, CreatedAt: at,
	})
	if uniqueViolation(err, credentialsEmailKey) {
		return repository.ErrEmailInUse
	}
	return err
}

func (r *CredentialRepository) FindByEmail(ctx context.Context, email string) (repository.Credential, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return repository.Credential{}, err
	}
	c, err := q.GetCredentialByEmail(ctx, email)
	if err != nil {
		return repository.Credential{}, notFound(err)
	}
	return repository.Credential{MemberID: c.MemberID, HouseholdID: c.HouseholdID, Email: c.Email, PasswordHash: c.PasswordHash}, nil
}

func (r *CredentialRepository) GetByMember(ctx context.Context, memberID uuid.UUID) (repository.Credential, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return repository.Credential{}, err
	}
	c, err := q.GetCredentialByMember(ctx, gen.GetCredentialByMemberParams{HouseholdID: household, MemberID: memberID})
	if err != nil {
		return repository.Credential{}, notFound(err)
	}
	return repository.Credential{MemberID: c.MemberID, HouseholdID: c.HouseholdID, Email: c.Email, PasswordHash: c.PasswordHash}, nil
}

// SessionRepository stores sessions.
type SessionRepository struct{}

func NewSessionRepository() *SessionRepository { return &SessionRepository{} }

func (r *SessionRepository) Create(ctx context.Context, s repository.Session) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return q.CreateSession(ctx, gen.CreateSessionParams{
		TokenHash: s.TokenHash, MemberID: s.MemberID, HouseholdID: household, CreatedAt: s.CreatedAt, ExpiresAt: s.ExpiresAt,
	})
}

func (r *SessionRepository) Get(ctx context.Context, tokenHash []byte) (repository.Session, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return repository.Session{}, err
	}
	s, err := q.GetSession(ctx, tokenHash)
	if err != nil {
		return repository.Session{}, notFound(err)
	}
	return repository.Session{
		TokenHash: s.TokenHash, MemberID: s.MemberID, HouseholdID: s.HouseholdID,
		LastUsedAt: s.LastUsedAt, ExpiresAt: s.ExpiresAt,
	}, nil
}

func (r *SessionRepository) Touch(ctx context.Context, tokenHash []byte, lastUsedAt, expiresAt time.Time) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	n, err := q.TouchSession(ctx, gen.TouchSessionParams{TokenHash: tokenHash, LastUsedAt: lastUsedAt, ExpiresAt: expiresAt})
	if err == nil && n == 0 {
		// Ended between the read and the renewal (signed out on the device).
		return repository.ErrNotFound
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

func (r *SessionRepository) DeleteExpired(ctx context.Context, now time.Time) (int64, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteExpiredSessions(ctx, now)
}

// ThrottleRepository stores sign-in throttles.
type ThrottleRepository struct{}

func NewThrottleRepository() *ThrottleRepository { return &ThrottleRepository{} }

func (r *ThrottleRepository) Lock(ctx context.Context, key []byte) (repository.Throttle, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return repository.Throttle{}, err
	}
	// The usual case, a key with a row, costs one statement and writes
	// nothing; a new key is created and locked in one statement, so no sweep
	// or concurrent try can slip in between.
	t, err := q.FindThrottle(ctx, key)
	if err == nil {
		return throttle(t.Key, t.Failures, t.Level, t.BlockedUntil, t.LastFailureAt, t.CountingSince), nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return repository.Throttle{}, err
	}
	c, err := q.CreateThrottle(ctx, key)
	if err != nil {
		return repository.Throttle{}, err
	}
	return throttle(c.Key, c.Failures, c.Level, c.BlockedUntil, c.LastFailureAt, c.CountingSince), nil
}

func throttle(key []byte, failures, level int32, blockedUntil, lastFailureAt, countingSince *time.Time) repository.Throttle {
	return repository.Throttle{
		Key: key, Failures: int(failures), Level: int(level),
		BlockedUntil: blockedUntil, LastFailureAt: lastFailureAt, CountingSince: countingSince,
	}
}

func (r *ThrottleRepository) Save(ctx context.Context, t repository.Throttle, at time.Time) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	return q.SaveThrottle(ctx, gen.SaveThrottleParams{
		Key: t.Key, Failures: clampInt32(t.Failures), Level: clampInt32(t.Level),
		BlockedUntil: t.BlockedUntil, LastFailureAt: t.LastFailureAt, CountingSince: t.CountingSince, UpdatedAt: at,
	})
}

func (r *ThrottleRepository) DeleteStale(ctx context.Context, before, now time.Time) (int64, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteStaleThrottles(ctx, gen.DeleteStaleThrottlesParams{Before: before, Now: &now})
}

// RateLimitRepository stores fixed-window request counters.
type RateLimitRepository struct{}

func NewRateLimitRepository() *RateLimitRepository { return &RateLimitRepository{} }

func (r *RateLimitRepository) Hit(ctx context.Context, key []byte, now time.Time, window time.Duration) (repository.RateWindow, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return repository.RateWindow{}, err
	}
	w, err := q.HitRateLimit(ctx, gen.HitRateLimitParams{Key: key, Now: now, WindowOver: now.Add(-window)})
	if err != nil {
		return repository.RateWindow{}, err
	}
	return repository.RateWindow{Start: w.WindowStart, Hits: int(w.Hits)}, nil
}

func (r *RateLimitRepository) DeleteStale(ctx context.Context, before time.Time) (int64, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteStaleRateLimits(ctx, before)
}

// clampInt32 keeps a counter within the column's range.
func clampInt32(n int) int32 {
	return int32(max(0, min(n, 1<<31-1))) //nolint:gosec // clamped to the int32 range just above
}
