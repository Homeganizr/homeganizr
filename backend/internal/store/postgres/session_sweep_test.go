package postgres

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The session sweep deletes the expired sessions it can lock and passes over
// any that another transaction holds, without waiting for them.

// sweepSessions runs one session sweep. One that waits for a
// lock fails within lock_timeout, so a regression shows as an error rather
// than a hang.
func (d testDB) sweepSessions(t *testing.T) (int64, error) {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	var n int64
	err := NewTransactor(d.app).Do(ctx, func(ctx context.Context) error {
		tx := txOf(ctx)
		if _, err := tx.Exec(ctx, `SET LOCAL lock_timeout = '1s'`); err != nil {
			return err
		}
		var err error
		n, err = NewSessionRepository().DeleteExpired(ctx, time.Now(), 1000)
		return err
	})
	return n, err
}

// sweepFixture is a household of Sam, Kim and Lou. Each of the three has one
// expired session and one live one.
type sweepFixture struct {
	d              testDB
	sam, kim       uuid.UUID
	kimExpired     []byte
	expired, live  [][]byte
	expiredNotKims [][]byte
}

func newSweepFixture(t *testing.T) sweepFixture {
	t.Helper()
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	kim, lou := d.addMember(t, "Kim", "yellow"), d.addMember(t, "Lou", "lime")
	now := time.Now()
	insert := func(label string, member uuid.UUID, left time.Duration) []byte {
		t.Helper()
		device, _ := d.device(t, member, label)
		hash := sessionHash(label)
		d.insertSession(t, member, device, hash, now.Add(-3*time.Hour), now.Add(left))
		return hash
	}
	f := sweepFixture{d: d, sam: sam, kim: kim, kimExpired: insert("kim expired", kim, -time.Hour)}
	f.expiredNotKims = [][]byte{insert("sam expired", sam, -2*time.Hour), insert("lou expired", lou, -time.Second)}
	f.expired = append([][]byte{f.kimExpired}, f.expiredNotKims...)
	f.live = [][]byte{insert("kim live", kim, 24*time.Hour), insert("sam live", sam, time.Minute), insert("lou live", lou, 30*24*time.Hour)}
	return f
}

// present reports whether a session with the hash is stored.
func (f sweepFixture) present(t *testing.T, hash []byte) bool {
	t.Helper()
	return count(t, t.Context(), f.d.owner, `SELECT count(*) FROM sessions WHERE token_hash = $1`, hash) == 1
}

func (f sweepFixture) requireLiveKept(t *testing.T) {
	t.Helper()
	for _, h := range f.live {
		assert.True(t, f.present(t, h), "a live session is never swept")
	}
}

// With nothing held, a sweep deletes every expired session, at most as many
// as asked, and no live one.
func TestTheSessionSweepDeletesEveryExpiredSession(t *testing.T) {
	f := newSweepFixture(t)
	sweep := func() int64 {
		t.Helper()
		var n int64
		require.NoError(t, f.d.in(t, func(ctx context.Context) error {
			var err error
			n, err = NewSessionRepository().DeleteExpired(ctx, time.Now(), 2)
			return err
		}))
		return n
	}
	assert.Equal(t, int64(2), sweep())
	assert.Equal(t, int64(1), sweep())
	for _, h := range f.expired {
		assert.False(t, f.present(t, h))
	}
	assert.Zero(t, sweep(), "nothing is left to sweep")
	f.requireLiveKept(t)
}

// A removal of Kim, done through the app's own path and left uncommitted,
// holds Kim's sessions, expired or not, until it ends. The sweep meanwhile
// returns at once: it deletes the other expired sessions and passes over
// Kim's, rather than waiting for a row the removal holds while holding
// others, which is how the two could deadlock. When the removal rolls back,
// Kim's expired session is still there, and the next sweep deletes it.
func TestTheSessionSweepPassesOverASessionARemovalHolds(t *testing.T) {
	f := newSweepFixture(t)
	removing := func(ctx context.Context) error {
		if err := NewTaskRepository().Lock(ctx); err != nil {
			return err
		}
		return NewMemberRepository().Delete(ctx, f.kim, f.sam, at)
	}
	rollingBack := func(ctx context.Context, fn func(ctx context.Context) error) error {
		err := NewTransactor(f.d.app).Do(ctx, func(ctx context.Context) error {
			if err := fn(ctx); err != nil {
				return err
			}
			return errRollback
		})
		if errors.Is(err, errRollback) {
			return nil
		}
		return err
	}
	end := heldTx(t, rollingBack, removing)

	n, err := f.d.sweepSessions(t)
	require.NoError(t, err, "the sweep does not wait for the sessions the removal holds")
	assert.Equal(t, int64(len(f.expiredNotKims)), n, "the expired sessions no one holds")
	for _, h := range f.expiredNotKims {
		assert.False(t, f.present(t, h))
	}
	assert.True(t, f.present(t, f.kimExpired), "Kim's expired session is the removal's, which has not ended")
	f.requireLiveKept(t)

	require.NoError(t, end())
	assert.Zero(t, count(t, t.Context(), f.d.owner, `SELECT count(*) FROM members WHERE id = $1 AND deleted_at IS NOT NULL`, f.kim),
		"the removal rolled back")
	assert.True(t, f.present(t, f.kimExpired), "and left Kim's sessions")

	n, err = f.d.sweepSessions(t)
	require.NoError(t, err)
	assert.Equal(t, int64(1), n, "the next sweep deletes the session it passed over")
	assert.False(t, f.present(t, f.kimExpired))
	f.requireLiveKept(t)
}
