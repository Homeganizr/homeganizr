package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/postgres/gen"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

// The identity repositories take their queries from the transaction in the
// context: the identity transaction (IdentityTransactor.Do), or the
// household transaction that creates a household with its first member.

// CredentialRepository stores credentials.
type CredentialRepository struct{}

func NewCredentialRepository() *CredentialRepository { return &CredentialRepository{} }

// credentialsEmailKey is the unique index on lower(email).
const credentialsEmailKey = "credentials_email_key"

func (r *CredentialRepository) Create(ctx context.Context, c repository.Credential, at time.Time) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	err = q.CreateCredential(ctx, gen.CreateCredentialParams{
		MemberID: c.MemberID, HouseholdID: c.HouseholdID, Email: c.Email, PasswordHash: c.PasswordHash, CreatedAt: at,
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
	q, err := identityQueries(ctx)
	if err != nil {
		return repository.Credential{}, err
	}
	c, err := q.GetCredentialByMember(ctx, memberID)
	if err != nil {
		return repository.Credential{}, notFound(err)
	}
	return repository.Credential{MemberID: c.MemberID, HouseholdID: c.HouseholdID, Email: c.Email, PasswordHash: c.PasswordHash}, nil
}

// SessionRepository stores sessions.
type SessionRepository struct{}

func NewSessionRepository() *SessionRepository { return &SessionRepository{} }

func (r *SessionRepository) Create(ctx context.Context, s repository.Session) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	return q.CreateSession(ctx, gen.CreateSessionParams{
		TokenHash: s.TokenHash, MemberID: s.MemberID, HouseholdID: s.HouseholdID, CreatedAt: s.CreatedAt, ExpiresAt: s.ExpiresAt,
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
		CreatedAt: s.CreatedAt, LastUsedAt: s.LastUsedAt, ExpiresAt: s.ExpiresAt,
	}, nil
}

func (r *SessionRepository) Touch(ctx context.Context, tokenHash []byte, lastUsedAt, expiresAt time.Time) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	return q.TouchSession(ctx, gen.TouchSessionParams{TokenHash: tokenHash, LastUsedAt: lastUsedAt, ExpiresAt: expiresAt})
}

func (r *SessionRepository) Delete(ctx context.Context, tokenHash []byte) (bool, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.DeleteSession(ctx, tokenHash)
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
	if err := q.EnsureThrottle(ctx, key); err != nil {
		return repository.Throttle{}, err
	}
	t, err := q.LockThrottle(ctx, key)
	if err != nil {
		return repository.Throttle{}, notFound(err)
	}
	return repository.Throttle{
		Key: t.Key, Failures: int(t.Failures), Level: int(t.Level), BlockedUntil: t.BlockedUntil, LastFailureAt: t.LastFailureAt,
	}, nil
}

func (r *ThrottleRepository) Save(ctx context.Context, t repository.Throttle, at time.Time) error {
	q, err := identityQueries(ctx)
	if err != nil {
		return err
	}
	return q.SaveThrottle(ctx, gen.SaveThrottleParams{
		Key: t.Key, Failures: clampInt32(t.Failures), Level: clampInt32(t.Level),
		BlockedUntil: t.BlockedUntil, LastFailureAt: t.LastFailureAt, UpdatedAt: at,
	})
}

func (r *ThrottleRepository) DeleteStale(ctx context.Context, before time.Time) (int64, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return 0, err
	}
	return q.DeleteStaleThrottles(ctx, before)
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
