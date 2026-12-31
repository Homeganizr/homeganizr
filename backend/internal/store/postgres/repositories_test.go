package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func TestHouseholdAndMemberRepositories(t *testing.T) {
	d := newTestDB(t)
	households, members := NewHouseholdRepository(), NewMemberRepository()
	memberID := newID()

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		found, err := households.Exists(ctx)
		require.NoError(t, err)
		assert.False(t, found)
		_, err = households.Get(ctx)
		require.ErrorIs(t, err, store.ErrNotFound)
		require.NoError(t, households.Create(ctx, store.Household{TimeZone: "Europe/Paris", CreatedAt: at}))
		m, err := members.Create(ctx, store.NewMember{ID: memberID, Name: "Ada", Colour: "magenta", Language: "fr", Owner: true, CreatedAt: at})
		require.NoError(t, err)
		assert.Equal(t, memberID, m.ID)
		assert.True(t, m.Owner)
		return nil
	}))
	assert.ErrorIs(t, d.in(t, func(ctx context.Context) error {
		return households.Create(ctx, store.Household{TimeZone: "UTC", CreatedAt: at})
	}), store.ErrHouseholdExists, "a server has one household")

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		found, err := households.Exists(ctx)
		require.NoError(t, err)
		assert.True(t, found)
		h, err := households.Get(ctx)
		require.NoError(t, err)
		assert.Equal(t, "Europe/Paris", h.TimeZone)
		assert.True(t, at.Equal(h.CreatedAt))
		m, err := members.UpdatePreferences(ctx, memberID, store.MemberPreferences{Language: "es"}, at.Add(time.Minute))
		require.NoError(t, err)
		assert.Equal(t, "es", m.Language)
		got, err := members.Get(ctx, memberID)
		require.NoError(t, err)
		assert.Equal(t, "es", got.Language)
		_, err = members.Get(ctx, newID())
		require.ErrorIs(t, err, store.ErrNotFound)
		return nil
	}))
}

func TestCredentialRepository(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "seed@example.com")
	other := d.addMember(t, "Bea", "lime")
	credentials := NewCredentialRepository()

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		c, err := credentials.FindByEmail(ctx, "seed@example.com")
		require.NoError(t, err)
		assert.Equal(t, member, c.MemberID)
		_, err = credentials.FindByEmail(ctx, "nobody@example.com")
		require.ErrorIs(t, err, store.ErrNotFound)
		c, err = credentials.GetByMember(ctx, member)
		require.NoError(t, err)
		assert.Equal(t, "seed@example.com", c.Email)
		_, err = credentials.GetByMember(ctx, other)
		require.ErrorIs(t, err, store.ErrNotFound, "a member who has none")
		return nil
	}))
	assert.ErrorIs(t, d.in(t, func(ctx context.Context) error {
		return credentials.Create(ctx, store.Credential{MemberID: other, Email: "seed@example.com", PasswordHash: "$argon2id$x"}, at)
	}), store.ErrEmailInUse)
}

func TestSessionRepository(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "seed@example.com")
	device, _ := d.device(t, member, "phone")
	sessions := NewSessionRepository()
	hash, unknown := sessionHash("phone"), sessionHash("unknown")

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		require.NoError(t, sessions.Create(ctx, store.Session{
			TokenHash: hash, MemberID: member, DeviceID: device, CreatedAt: at, LastUsedAt: at, ExpiresAt: at.Add(time.Hour),
		}))
		s, err := sessions.Get(ctx, hash)
		require.NoError(t, err)
		assert.Equal(t, member, s.MemberID)
		assert.Equal(t, device, s.DeviceID)
		assert.True(t, s.CreatedAt.Equal(at))
		assert.True(t, s.ExpiresAt.Equal(at.Add(time.Hour)))
		_, err = sessions.Get(ctx, unknown)
		require.ErrorIs(t, err, store.ErrNotFound)

		require.NoError(t, sessions.Touch(ctx, hash, at.Add(time.Minute), at.Add(2*time.Hour), auth.SessionMaxLife))
		s, err = sessions.Get(ctx, hash)
		require.NoError(t, err)
		assert.True(t, s.LastUsedAt.Equal(at.Add(time.Minute)))
		assert.True(t, s.ExpiresAt.Equal(at.Add(2*time.Hour)))
		require.ErrorIs(t, sessions.Touch(ctx, unknown, at, at, auth.SessionMaxLife), store.ErrNotFound)

		deleted, err := sessions.Delete(ctx, hash)
		require.NoError(t, err)
		assert.True(t, deleted)
		deleted, err = sessions.Delete(ctx, hash)
		require.NoError(t, err)
		assert.False(t, deleted)
		return nil
	}))
}

// A device has one session at a time: the database refuses a second.
func TestADeviceHasOneSession(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "seed@example.com")
	device, _ := d.device(t, member, "phone")
	d.insertSession(t, member, device, sessionHash("first"), at, at.Add(time.Hour))
	_, err := d.owner.Exec(t.Context(), `INSERT INTO sessions (token_hash, member_id, device_id, created_at, last_used_at, expires_at)
		VALUES ($1, $2, $3, now(), now(), now())`, sessionHash("second"), member, device)
	assert.Equal(t, codeUniqueViolation, pgCode(err))
}

// The session is read with its member in one statement, and a removed
// member's session comes back with none.
func TestASessionIsReadWithItsCurrentMember(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "seed@example.com")
	member := d.addMember(t, "Kim", "sky")
	device, _ := d.device(t, member, "phone")
	sessions := NewSessionRepository()
	hash := sessionHash("phone")
	d.insertSession(t, member, device, hash, at, at.Add(time.Hour))
	read := func() (got store.IdentifiedSession) {
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			var err error
			got, err = sessions.GetWithMember(ctx, hash)
			return err
		}))
		return got
	}

	got := read()
	assert.Equal(t, member, got.MemberID)
	assert.Equal(t, device, got.DeviceID)
	require.NotNil(t, got.Member)
	assert.NotEmpty(t, got.Member.Language)
	assert.Empty(t, got.Member.TimeFormat, "not chosen")

	_, err := d.owner.Exec(t.Context(), `UPDATE members SET time_format = 'h24' WHERE id = $1`, member)
	require.NoError(t, err)
	assert.Equal(t, "h24", read().Member.TimeFormat)

	_, err = d.owner.Exec(t.Context(), `UPDATE members SET deleted_at = now(), deleted_by = id, name = '' WHERE id = $1`, member)
	require.NoError(t, err)
	got = read()
	assert.Equal(t, member, got.MemberID, "the session is still read, to be ended when it is over")
	assert.Nil(t, got.Member)

	require.ErrorIs(t, d.in(t, func(ctx context.Context) error {
		_, err := sessions.GetWithMember(ctx, sessionHash("unknown"))
		return err
	}), store.ErrNotFound)
}
