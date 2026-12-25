package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Signing out everywhere else marks every device of the member but one, with
// when and by whom, and erases the marker hashes; a device of another member
// is untouched.
func TestRemovingEveryDeviceButOne(t *testing.T) {
	d := newTestDB(t)
	ada := d.household(t, "a@example.com")
	pat := d.addMember(t, "Pat", "yellow")
	keep, _ := d.device(t, ada, "ada keep")
	second, _ := d.device(t, ada, "ada second")
	third, _ := d.device(t, ada, "ada third")
	patDevice, _ := d.device(t, pat, "pat")
	repo := NewDeviceRepository()

	state := func(id uuid.UUID) (removed bool, by *uuid.UUID, erased bool) {
		t.Helper()
		var removedAt *time.Time
		require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT removed_at, removed_by, marker_hash IS NULL FROM devices WHERE id = $1`, id).Scan(&removedAt, &by, &erased))
		return removedAt != nil, by, erased
	}

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return repo.RemoveAllBut(ctx, ada, keep, at)
	}))
	for _, id := range []uuid.UUID{second, third} {
		removed, by, erased := state(id)
		assert.True(t, removed)
		require.NotNil(t, by)
		assert.Equal(t, ada, *by, "removed by the member")
		assert.True(t, erased, "a marked device can never match a marker again")
	}
	for name, id := range map[string]uuid.UUID{"the asking device": keep, "another member's": patDevice} {
		removed, _, erased := state(id)
		assert.False(t, removed, name)
		assert.False(t, erased, name)
	}

	// With no device to keep, every device goes.
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return repo.RemoveAllBut(ctx, ada, uuid.Nil, at)
	}))
	removed, _, _ := state(keep)
	assert.True(t, removed)
	removed, _, _ = state(patDevice)
	assert.False(t, removed)
}

// It takes every device of the member, the one that stays included,
// before it changes any: a sign-in of that device that holds it cannot be met
// by a statement that holds another device and waits for it.
func TestRemovingEveryDeviceButOneTakesThatOneToo(t *testing.T) {
	d := newTestDB(t)
	ada := d.household(t, "a@example.com")
	keep, _ := d.device(t, ada, "ada keep")
	other, _ := d.device(t, ada, "ada other")
	repo := NewDeviceRepository()

	holder, err := d.owner.Begin(t.Context())
	require.NoError(t, err)
	released := false
	defer func() {
		if !released {
			_ = holder.Rollback(context.WithoutCancel(t.Context()))
		}
	}()
	_, err = holder.Exec(t.Context(), `SELECT 1 FROM devices WHERE id = $1 FOR UPDATE`, keep)
	require.NoError(t, err)

	done := make(chan error, 1)
	go func() {
		done <- d.in(t, func(ctx context.Context) error {
			return repo.RemoveAllBut(ctx, ada, keep, time.Now())
		})
	}()
	d.waitsForALock(t, "devices")
	select {
	case err := <-done:
		t.Fatalf("it did not wait for the asking device: %v", err)
	case <-time.After(100 * time.Millisecond):
	}
	var removed bool
	require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT removed_at IS NOT NULL FROM devices WHERE id = $1`, other).Scan(&removed))
	assert.False(t, removed, "nothing is changed before every device is held")
	require.NoError(t, holder.Rollback(t.Context()))
	released = true
	require.NoError(t, <-done)
}

// insertSession inserts a session with the start and end it is given: a row
// of any age.
func (d testDB) insertSession(t *testing.T, member, device uuid.UUID, hash []byte, created, expires time.Time) {
	t.Helper()
	d.exec(t, `INSERT INTO sessions (token_hash, member_id, device_id, created_at, last_used_at, expires_at)
		VALUES ($1, $2, $3, $4, $4, $5)`, hash, member, device, created, expires)
}

// A renewal never writes an end past the session's absolute end, whatever the
// caller passes; the session's start is read, and never changes.
func TestRenewingASessionNeverPassesItsAbsoluteEnd(t *testing.T) {
	d := newTestDB(t)
	ada := d.household(t, "a@example.com")
	repo := NewSessionRepository()
	now := time.Now().UTC().Truncate(time.Microsecond)
	insert := func(label string, age, left time.Duration) []byte {
		t.Helper()
		device, _ := d.device(t, ada, label)
		hash := sessionHash(label)
		d.insertSession(t, ada, device, hash, now.Add(-age), now.Add(left))
		return hash
	}
	young, old := insert("young", time.Hour, time.Hour), insert("old", 89*24*time.Hour, time.Hour)
	past := insert("past its end", 200*24*time.Hour, 100*24*time.Hour)

	touch := func(hash []byte, asked time.Time) store.Session {
		t.Helper()
		var s store.Session
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			require.NoError(t, repo.Touch(ctx, hash, now, asked, auth.SessionMaxLife))
			var err error
			s, err = repo.Get(ctx, hash)
			return err
		}))
		return s
	}
	s := touch(young, now.Add(30*24*time.Hour))
	assert.WithinDuration(t, now.Add(30*24*time.Hour), s.ExpiresAt, time.Millisecond, "an ordinary renewal is as asked")
	s = touch(old, now.Add(30*24*time.Hour))
	assert.WithinDuration(t, now.Add(-89*24*time.Hour).Add(auth.SessionMaxLife), s.ExpiresAt, time.Millisecond, "a session near its end is held to it")
	assert.WithinDuration(t, now.Add(-89*24*time.Hour), s.CreatedAt, time.Millisecond, "its start is read, never written")
	s = touch(old, now.Add(1000*24*time.Hour))
	assert.WithinDuration(t, now.Add(-89*24*time.Hour).Add(auth.SessionMaxLife), s.ExpiresAt, time.Millisecond, "whatever the caller asks")
	s = touch(past, now.Add(30*24*time.Hour))
	assert.True(t, s.ExpiresAt.Before(now), "a row past its absolute end is renewed to a time already gone, never to the future: %v", s.ExpiresAt)
}

// Every session of a member ends, and nobody else's.
func TestEveryOneOfAMembersSessionsEnds(t *testing.T) {
	d := newTestDB(t)
	ada := d.household(t, "a@example.com")
	pat := d.addMember(t, "Pat", "yellow")
	phone, laptop, pats := d.session(t, ada, "phone"), d.session(t, ada, "laptop"), d.session(t, pat, "pat")

	var ended []store.EndedSession
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		ended, err = NewSessionRepository().DeleteAllOf(ctx, ada)
		return err
	}))
	hashes := make([][]byte, 0, len(ended))
	for _, e := range ended {
		assert.Equal(t, ada, e.MemberID)
		hashes = append(hashes, e.TokenHash)
	}
	assert.ElementsMatch(t, [][]byte{phone, laptop}, hashes)
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions WHERE token_hash = $1`, pats))
}

// The device list counts a session as signed in only inside its absolute end,
// as the application counts it (auth.SessionMaxLife, passed in). The sweep is
// not about that end: it takes expired sessions by their index and leaves one
// that is past its absolute end but not expired, which the lookup refuses and
// deletes at its next use.
func TestTheDeviceListHoldsASessionToItsAbsoluteEndAndTheSweepDoesNotScanForIt(t *testing.T) {
	d := newTestDB(t)
	ada := d.household(t, "a@example.com")
	now := time.Now().UTC().Truncate(time.Microsecond)
	young, _ := d.device(t, ada, "young")
	old, _ := d.device(t, ada, "old")
	d.insertSession(t, ada, young, sessionHash("young"), now.Add(-time.Hour), now.Add(time.Hour))
	d.insertSession(t, ada, old, sessionHash("old"), now.Add(-100*24*time.Hour), now.Add(10*24*time.Hour))

	listed := map[uuid.UUID]bool{}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		rows, err := NewDeviceRepository().ListForMember(ctx, ada, now, now.Add(-90*24*time.Hour), now.Add(-auth.SessionMaxLife))
		require.NoError(t, err)
		for _, r := range rows {
			listed[r.ID] = r.SignedIn
		}
		return nil
	}))
	assert.Equal(t, map[uuid.UUID]bool{young: true, old: false}, listed, "a session past its absolute end is not signed in, whatever its end says")

	n, err := d.sweepSessions(t)
	require.NoError(t, err)
	assert.Equal(t, int64(0), n, "neither is expired: the sweep leaves the one past its absolute end to the lookup")
	assert.Equal(t, 2, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions`))
	d.exec(t, `UPDATE sessions SET expires_at = now() - interval '1 minute' WHERE device_id = $1`, old)
	n, err = d.sweepSessions(t)
	require.NoError(t, err)
	assert.Equal(t, int64(1), n, "an expired one goes")
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions`))
}
