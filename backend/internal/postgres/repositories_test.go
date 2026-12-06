package postgres

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/lookup"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// The repositories against a real PostgreSQL, as the application role.

var at = time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)

// inHousehold runs fn in a household transaction of hh.
func (d tenancyDB) inHousehold(t *testing.T, hh uuid.UUID, fn func(ctx context.Context) error) error {
	t.Helper()
	return NewTransactor(d.app).Do(tenant.With(t.Context(), hh), fn)
}

// inIdentity runs fn in an identity transaction that presents nothing.
func (d tenancyDB) inIdentity(t *testing.T, fn func(ctx context.Context) error) error {
	t.Helper()
	return NewIdentityTransactor(d.app).Do(t.Context(), fn)
}

// inIdentityPresenting runs fn in an identity transaction presenting what
// ctx presents (lookup.WithEmail, lookup.WithSession).
func (d tenancyDB) inIdentityPresenting(t *testing.T, ctx context.Context, fn func(ctx context.Context) error) error {
	t.Helper()
	return NewIdentityTransactor(d.app).Do(ctx, fn)
}

func TestHouseholdAndMemberRepositories(t *testing.T) {
	d := newTenancyDB(t)
	households, members := NewHouseholdRepository(), NewMemberRepository()
	a, b := uuid.Must(uuid.NewV7()), uuid.Must(uuid.NewV7())
	memberID := uuid.Must(uuid.NewV7())

	require.NoError(t, d.inHousehold(t, a, func(ctx context.Context) error {
		h, err := households.Create(ctx, "Europe/Paris", at)
		require.NoError(t, err)
		assert.Equal(t, a, h.ID, "the household takes the tenant's id")
		assert.Equal(t, "Europe/Paris", h.TimeZone)
		m, err := members.Create(ctx, repository.NewMember{ID: memberID, Name: "Ada", Colour: "magenta", Language: "fr", Owner: true, CreatedAt: at})
		require.NoError(t, err)
		assert.Equal(t, a, m.HouseholdID)
		assert.True(t, m.Owner)
		return nil
	}))
	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		_, err := households.Create(ctx, "UTC", at)
		return err
	}))

	require.NoError(t, d.inHousehold(t, a, func(ctx context.Context) error {
		h, err := households.Get(ctx)
		require.NoError(t, err)
		assert.Equal(t, a, h.ID)
		m, err := members.UpdateLanguage(ctx, memberID, "es", at.Add(time.Minute))
		require.NoError(t, err)
		assert.Equal(t, "es", m.Language)
		got, err := members.Get(ctx, memberID)
		require.NoError(t, err)
		assert.Equal(t, "es", got.Language)
		return nil
	}))

	// From household b, a's member does not exist.
	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		_, err := members.Get(ctx, memberID)
		assert.ErrorIs(t, err, repository.ErrNotFound)
		_, err = members.UpdateLanguage(ctx, memberID, "en", at)
		assert.ErrorIs(t, err, repository.ErrNotFound)
		h, err := households.Get(ctx)
		require.NoError(t, err)
		assert.Equal(t, b, h.ID)
		return nil
	}))

	// Outside a household transaction the repositories refuse to run.
	_, err := households.Get(t.Context())
	assert.ErrorIs(t, err, ErrNoTransaction)
	err = d.inIdentity(t, func(ctx context.Context) error {
		_, err := members.Get(ctx, memberID)
		return err
	})
	assert.ErrorIs(t, err, ErrNotHouseholdTransaction)
}

func TestCredentialRepository(t *testing.T) {
	d := newTenancyDB(t)
	hh, member := d.household(t, "seed@example.com")
	credentials := NewCredentialRepository()

	require.NoError(t, d.inIdentityPresenting(t, lookup.WithEmail(t.Context(), "seed@example.com"), func(ctx context.Context) error {
		c, err := credentials.FindByEmail(ctx, "seed@example.com")
		require.NoError(t, err)
		assert.Equal(t, member, c.MemberID)
		assert.Equal(t, hh, c.HouseholdID)
		_, err = credentials.FindByEmail(ctx, "nobody@example.com")
		assert.ErrorIs(t, err, repository.ErrNotFound, "only the email presented is visible")
		return nil
	}))
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		_, err := credentials.FindByEmail(ctx, "seed@example.com")
		assert.ErrorIs(t, err, repository.ErrNotFound, "an email that is not presented is not found")
		return nil
	}))

	other := uuid.Must(uuid.NewV7())
	err := d.inHousehold(t, hh, func(ctx context.Context) error {
		if _, err := NewMemberRepository().Create(ctx, repository.NewMember{ID: other, Name: "Bea", Colour: "lime", Language: "en", CreatedAt: at}); err != nil {
			return err
		}
		return credentials.Create(ctx, repository.Credential{MemberID: other, Email: "seed@example.com", PasswordHash: "$argon2id$x"}, at)
	})
	assert.ErrorIs(t, err, repository.ErrEmailInUse)

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		c, err := credentials.GetByMember(ctx, member)
		require.NoError(t, err)
		assert.Equal(t, "seed@example.com", c.Email)
		return nil
	}))

	// Another household does not see this member's credential.
	b, _ := d.household(t, "b@example.com")
	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		_, err := credentials.GetByMember(ctx, member)
		assert.ErrorIs(t, err, repository.ErrNotFound)
		return nil
	}))

	// Each method refuses the other kind of transaction.
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		_, err := credentials.GetByMember(ctx, member)
		require.ErrorIs(t, err, ErrNotHouseholdTransaction)
		err = credentials.Create(ctx, repository.Credential{MemberID: member, Email: "x@example.com", PasswordHash: "$argon2id$x"}, at)
		require.ErrorIs(t, err, ErrNotHouseholdTransaction)
		return nil
	}))
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		_, err := credentials.FindByEmail(ctx, "seed@example.com")
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		return nil
	}))
}

func TestSessionRepository(t *testing.T) {
	d := newTenancyDB(t)
	hh, member := d.household(t, "seed@example.com")
	sessions := NewSessionRepository()
	hash := make([]byte, 32)
	hash[0] = 1
	stale := make([]byte, 32)
	stale[0] = 2
	ended := make([]byte, 32)
	ended[0] = 3

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		for _, s := range []struct {
			hash []byte
			ttl  time.Duration
		}{{hash, time.Hour}, {stale, time.Minute}, {ended, time.Hour}} {
			require.NoError(t, sessions.Create(ctx, repository.Session{TokenHash: s.hash, MemberID: member, CreatedAt: at, LastUsedAt: at, ExpiresAt: at.Add(s.ttl)}))
		}
		return nil
	}))

	require.NoError(t, d.inIdentityPresenting(t, lookup.WithSession(t.Context(), hash), func(ctx context.Context) error {
		s, err := sessions.Get(ctx, hash)
		require.NoError(t, err)
		assert.Equal(t, member, s.MemberID)
		assert.Equal(t, hh, s.HouseholdID)
		assert.True(t, s.ExpiresAt.Equal(at.Add(time.Hour)))

		_, err = sessions.Get(ctx, stale)
		require.ErrorIs(t, err, repository.ErrNotFound, "a session that is not presented is not visible")

		require.NoError(t, sessions.Touch(ctx, hash, at.Add(time.Minute), at.Add(2*time.Hour)))
		s, err = sessions.Get(ctx, hash)
		require.NoError(t, err)
		assert.True(t, s.LastUsedAt.Equal(at.Add(time.Minute)))
		assert.True(t, s.ExpiresAt.Equal(at.Add(2*time.Hour)))
		require.ErrorIs(t, sessions.Touch(ctx, stale, at, at), repository.ErrNotFound)
		return nil
	}))

	// The sweep deletes expired sessions it cannot see.
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		n, err := sessions.DeleteExpired(ctx, at.Add(30*time.Minute))
		require.NoError(t, err)
		assert.Equal(t, int64(1), n)
		return nil
	}))
	assert.Zero(t, count(t, t.Context(), d.admin, `SELECT count(*) FROM sessions WHERE token_hash = $1`, stale))

	// A device signs out through its household.
	b, _ := d.household(t, "b@example.com")
	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		gone, err := sessions.End(ctx, ended)
		require.NoError(t, err)
		assert.False(t, gone, "another household cannot end it")
		return nil
	}))
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		gone, err := sessions.End(ctx, ended)
		require.NoError(t, err)
		assert.True(t, gone)
		return nil
	}))

	require.NoError(t, d.inIdentityPresenting(t, lookup.WithSession(t.Context(), hash), func(ctx context.Context) error {
		deleted, err := sessions.Delete(ctx, hash)
		require.NoError(t, err)
		assert.True(t, deleted)
		deleted, err = sessions.Delete(ctx, hash)
		require.NoError(t, err)
		assert.False(t, deleted)
		return nil
	}))

	// Each method refuses the other kind of transaction.
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		require.ErrorIs(t, sessions.Create(ctx, repository.Session{TokenHash: hash, MemberID: member, ExpiresAt: at}), ErrNotHouseholdTransaction)
		_, err := sessions.End(ctx, hash)
		require.ErrorIs(t, err, ErrNotHouseholdTransaction)
		return nil
	}))
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		_, err := sessions.Get(ctx, hash)
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		require.ErrorIs(t, sessions.Touch(ctx, hash, at, at), ErrNotIdentityTransaction)
		_, err = sessions.Delete(ctx, hash)
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		_, err = sessions.DeleteExpired(ctx, at)
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		return nil
	}))
}

func TestThrottleRepository(t *testing.T) {
	d := newTenancyDB(t)
	throttles := NewThrottleRepository()
	key := make([]byte, 32)
	key[0] = 7
	until := at.Add(time.Minute)

	// A fresh key's row disappears with a transaction that rolls back.
	boom := errors.New("boom")
	require.ErrorIs(t, d.inIdentity(t, func(ctx context.Context) error {
		th, err := throttles.Lock(ctx, key)
		require.NoError(t, err)
		assert.Zero(t, th.Failures, "a fresh throttle")
		return boom
	}), boom)
	assert.Zero(t, count(t, t.Context(), d.admin, `SELECT count(*) FROM sign_in_throttles`))

	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		th, err := throttles.Lock(ctx, key)
		require.NoError(t, err)
		assert.Nil(t, th.BlockedUntil)
		th.Failures, th.Level, th.BlockedUntil, th.LastFailureAt, th.CountingSince = 3, 1, &until, &at, &at
		return throttles.Save(ctx, th, at)
	}))
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		th, err := throttles.Lock(ctx, key)
		require.NoError(t, err)
		assert.Equal(t, 3, th.Failures)
		assert.Equal(t, 1, th.Level)
		require.NotNil(t, th.BlockedUntil)
		assert.True(t, th.BlockedUntil.Equal(until))
		require.NotNil(t, th.CountingSince)
		assert.True(t, th.CountingSince.Equal(at))

		n, err := throttles.DeleteStale(ctx, at.Add(time.Second), at.Add(30*time.Second))
		require.NoError(t, err)
		assert.Zero(t, n, "still paused: kept")
		n, err = throttles.DeleteStale(ctx, at, at.Add(2*time.Minute))
		require.NoError(t, err)
		assert.Zero(t, n, "touched since: kept")
		n, err = throttles.DeleteStale(ctx, at.Add(time.Second), at.Add(2*time.Minute))
		require.NoError(t, err)
		assert.Equal(t, int64(1), n)
		return nil
	}))

	require.NoError(t, d.inHousehold(t, uuid.Must(uuid.NewV7()), func(ctx context.Context) error {
		_, err := throttles.Lock(ctx, key)
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		return nil
	}))
}

func TestRateLimitRepository(t *testing.T) {
	d := newTenancyDB(t)
	limits := NewRateLimitRepository()
	key := make([]byte, 32)
	key[0] = 9

	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		for i := 1; i <= 3; i++ {
			w, err := limits.Hit(ctx, key, at.Add(time.Duration(i)*time.Minute), time.Hour)
			require.NoError(t, err)
			assert.Equal(t, i, w.Hits)
			assert.True(t, w.Start.Equal(at.Add(time.Minute)), "the window starts at the first hit")
		}
		w, err := limits.Hit(ctx, key, at.Add(61*time.Minute), time.Hour)
		require.NoError(t, err)
		assert.Equal(t, 1, w.Hits, "a new window")
		assert.True(t, w.Start.Equal(at.Add(61*time.Minute)))

		n, err := limits.DeleteStale(ctx, at.Add(3*time.Hour))
		require.NoError(t, err)
		assert.Equal(t, int64(1), n)
		return nil
	}))
}
