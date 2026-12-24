package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/lookup"
	"github.com/homeganizr/homeganizr/backend/internal/store"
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
		m, err := members.Create(ctx, store.NewMember{ID: memberID, Name: "Ada", Colour: "magenta", Language: "fr", Owner: true, CreatedAt: at})
		require.NoError(t, err)
		assert.Equal(t, a, m.HouseholdID)
		assert.True(t, m.Owner)
		return nil
	}))
	assert.ErrorIs(t, d.inHousehold(t, b, func(ctx context.Context) error {
		_, err := households.Create(ctx, "UTC", at)
		return err
	}), store.ErrHouseholdExists, "a server has one household")

	require.NoError(t, d.inHousehold(t, a, func(ctx context.Context) error {
		h, err := households.Get(ctx)
		require.NoError(t, err)
		assert.Equal(t, a, h.ID)
		m, err := members.UpdatePreferences(ctx, memberID, store.MemberPreferences{Language: "es"}, at.Add(time.Minute))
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
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = members.UpdatePreferences(ctx, memberID, store.MemberPreferences{Language: "en"}, at)
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = households.Get(ctx)
		assert.ErrorIs(t, err, store.ErrNotFound)
		return nil
	}))

	// Whether there is a household is asked without naming one.
	exists := func(ctx context.Context) error {
		found, err := households.Exists(ctx)
		assert.True(t, found)
		return err
	}
	require.NoError(t, d.inIdentity(t, exists))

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
		assert.ErrorIs(t, err, store.ErrNotFound, "only the email presented is visible")
		return nil
	}))
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		_, err := credentials.FindByEmail(ctx, "seed@example.com")
		assert.ErrorIs(t, err, store.ErrNotFound, "an email that is not presented is not found")
		return nil
	}))

	other := uuid.Must(uuid.NewV7())
	err := d.inHousehold(t, hh, func(ctx context.Context) error {
		if _, err := NewMemberRepository().Create(ctx, store.NewMember{ID: other, Name: "Bea", Colour: "lime", Language: "en", CreatedAt: at}); err != nil {
			return err
		}
		return credentials.Create(ctx, store.Credential{MemberID: other, Email: "seed@example.com", PasswordHash: "$argon2id$x"}, at)
	})
	assert.ErrorIs(t, err, store.ErrEmailInUse)

	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		c, err := credentials.GetByMember(ctx, member)
		require.NoError(t, err)
		assert.Equal(t, "seed@example.com", c.Email)
		return nil
	}))

	// Another household does not see this member's credential.
	b := newID() // another household than the one there is
	require.NoError(t, d.inHousehold(t, b, func(ctx context.Context) error {
		_, err := credentials.GetByMember(ctx, member)
		assert.ErrorIs(t, err, store.ErrNotFound)
		return nil
	}))

	// Each method refuses the other kind of transaction.
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		_, err := credentials.GetByMember(ctx, member)
		require.ErrorIs(t, err, ErrNotHouseholdTransaction)
		err = credentials.Create(ctx, store.Credential{MemberID: member, Email: "x@example.com", PasswordHash: "$argon2id$x"}, at)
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
	// The sweep goes by the database's clock, so this test's times are real.
	at := time.Now().UTC().Truncate(time.Microsecond)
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
		}{{hash, time.Hour}, {stale, -time.Minute}, {ended, time.Hour}} {
			require.NoError(t, sessions.Create(ctx, store.Session{TokenHash: s.hash, MemberID: member, CreatedAt: at, LastUsedAt: at, ExpiresAt: at.Add(s.ttl)}))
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
		require.ErrorIs(t, err, store.ErrNotFound, "a session that is not presented is not visible")

		require.NoError(t, sessions.Touch(ctx, hash, at.Add(time.Minute), at.Add(2*time.Hour), auth.SessionMaxLife))
		s, err = sessions.Get(ctx, hash)
		require.NoError(t, err)
		assert.True(t, s.LastUsedAt.Equal(at.Add(time.Minute)))
		assert.True(t, s.ExpiresAt.Equal(at.Add(2*time.Hour)))
		require.ErrorIs(t, sessions.Touch(ctx, stale, at, at, auth.SessionMaxLife), store.ErrNotFound)
		return nil
	}))

	// The sweep deletes expired sessions it cannot see, and only those.
	require.NoError(t, d.inIdentity(t, func(ctx context.Context) error {
		n, err := sessions.DeleteExpired(ctx)
		require.NoError(t, err)
		assert.Equal(t, int64(1), n)
		n, err = sessions.DeleteExpired(ctx)
		require.NoError(t, err)
		assert.Zero(t, n, "called again, it finds nothing more")
		return nil
	}))
	assert.Zero(t, count(t, t.Context(), d.superuser, `SELECT count(*) FROM sessions WHERE token_hash = $1`, stale))
	assert.Equal(t, 2, count(t, t.Context(), d.superuser, `SELECT count(*) FROM sessions`), "the live sessions are kept")

	// A device signs out through its household.
	b := newID() // another household than the one there is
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
		require.ErrorIs(t, sessions.Create(ctx, store.Session{TokenHash: hash, MemberID: member, ExpiresAt: at}), ErrNotHouseholdTransaction)
		_, err := sessions.End(ctx, hash)
		require.ErrorIs(t, err, ErrNotHouseholdTransaction)
		return nil
	}))
	require.NoError(t, d.inHousehold(t, hh, func(ctx context.Context) error {
		_, err := sessions.Get(ctx, hash)
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		require.ErrorIs(t, sessions.Touch(ctx, hash, at, at, auth.SessionMaxLife), ErrNotIdentityTransaction)
		_, err = sessions.Delete(ctx, hash)
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		_, err = sessions.DeleteExpired(ctx)
		require.ErrorIs(t, err, ErrNotIdentityTransaction)
		return nil
	}))
}
