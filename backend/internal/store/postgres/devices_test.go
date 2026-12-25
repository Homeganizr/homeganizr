package postgres

import (
	"context"
	"crypto/sha256"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// device inserts a device of the member, last used now, and returns its id and
// the hash of its marker.
func (d testDB) device(t *testing.T, member uuid.UUID, marker string) (uuid.UUID, []byte) {
	t.Helper()
	id, hash := newID(), bytes32(marker)
	d.exec(t, `INSERT INTO devices (id, member_id, marker_hash, browser, system, created_at, last_used_at)
		VALUES ($1, $2, $3, 'firefox', 'linux', now(), now())`, id, member, hash)
	return id, hash
}

// bytes32 is a 32-byte hash made from a word.
func bytes32(word string) []byte {
	h := sha256.Sum256([]byte(word))
	return h[:]
}

// Removing a device marks it and erases its marker's hash; ending its sessions
// is a step of its own.
// Only a current device of the member's own is removed.
func TestRemovingADeviceIsLimitedToTheMembersOwn(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "lime")
	id, _ := d.device(t, sam, "marker")
	d.exec(t, `INSERT INTO sessions (token_hash, member_id, device_id, created_at, last_used_at, expires_at)
		VALUES (sha256('token'), $1, $2, now(), now(), now() + interval '1 day')`, sam, id)
	now := time.Now()
	remove := func(member uuid.UUID, usedAfter time.Time) error {
		return d.in(t, func(ctx context.Context) error {
			return NewDeviceRepository().Remove(ctx, member, id, now, usedAfter)
		})
	}
	longAgo := now.Add(-90 * 24 * time.Hour)
	assert.ErrorIs(t, remove(kim, longAgo), store.ErrNotFound, "another member")
	assert.ErrorIs(t, remove(sam, now.Add(time.Hour)), store.ErrNotFound, "a device last used before the cut-off is not a current one")
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions`))

	require.NoError(t, remove(sam, longAgo))
	var removedBy uuid.UUID
	var erased bool
	require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT removed_by, marker_hash IS NULL FROM devices WHERE id = $1`, id).Scan(&removedBy, &erased))
	assert.Equal(t, sam, removedBy)
	assert.True(t, erased)
	assert.ErrorIs(t, remove(sam, longAgo), store.ErrNotFound, "twice")
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		ended, err := NewDeviceRepository().EndSessions(ctx, []uuid.UUID{id})
		assert.Equal(t, []store.EndedSession{{TokenHash: bytes32("token"), MemberID: sam}}, ended)
		return err
	}))
	assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions`))
}

// Replacing the device's marker clears its count of wrong tries only when
// asked to: a session replaced without a password keeps the count and the
// pause.
func TestADevicesTriesSurviveARotationThatAsksNotToClearThem(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "lime")
	id, _ := d.device(t, sam, "marker")
	repo := NewDeviceRepository()
	now := time.Now().UTC().Truncate(time.Microsecond)
	until := now.Add(time.Minute)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return repo.SaveTries(ctx, id, store.Tries{Failures: 5, Level: 1, BlockedUntil: &until, LastFailureAt: &now, CountingSince: &now})
	}))
	assert.ErrorIs(t, d.in(t, func(ctx context.Context) error {
		_, err := repo.GetForUpdate(ctx, kim, id)
		return err
	}), store.ErrNotFound, "another member's device is not theirs to lock")

	read := func() store.Device {
		var got store.Device
		require.NoError(t, d.in(t, func(ctx context.Context) (err error) {
			got, err = repo.GetForUpdate(ctx, sam, id)
			return err
		}))
		return got
	}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return repo.Rotate(ctx, id, bytes32("new marker one"), "chrome", "linux", now.Add(time.Second), false)
	}))
	kept := read()
	assert.Equal(t, 5, kept.Tries.Failures)
	assert.Equal(t, 1, kept.Tries.Level)
	require.NotNil(t, kept.Tries.BlockedUntil)
	assert.Equal(t, "chrome", kept.Browser, "the label is renewed all the same")

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return repo.Rotate(ctx, id, bytes32("new marker two"), "chrome", "linux", now.Add(2*time.Second), true)
	}))
	cleared := read()
	assert.Zero(t, cleared.Tries.Failures)
	assert.Zero(t, cleared.Tries.Level)
	assert.Nil(t, cleared.Tries.BlockedUntil)
	assert.Nil(t, cleared.Tries.LastFailureAt)
	assert.Nil(t, cleared.Tries.CountingSince)
}
