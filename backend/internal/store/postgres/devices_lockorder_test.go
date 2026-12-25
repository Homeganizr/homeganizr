package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// memberWithADeviceAndSession is a second member, with a device and the
// session on it.
func (d testDB) memberWithADeviceAndSession(t *testing.T) (member, device uuid.UUID, session []byte) {
	t.Helper()
	member = d.addMember(t, "Pat", "sky")
	d.addCredential(t, member, "pat@example.com")
	device, _ = d.device(t, member, "marker")
	session = bytes32("session")
	d.insertSession(t, member, device, session, time.Now(), time.Now().Add(24*time.Hour))
	return member, device, session
}

// waitsForALock waits until a statement of the application role is waiting for
// a lock and its text holds fragment.
func (d testDB) waitsForALock(t *testing.T, fragment string) {
	t.Helper()
	require.Eventually(t, func() bool {
		var n int
		require.NoError(t, d.app.QueryRow(t.Context(),
			`SELECT count(*) FROM pg_stat_activity WHERE wait_event_type = 'Lock' AND query LIKE '%' || $1 || '%'`, fragment).Scan(&n))
		return n > 0
	}, 5*time.Second, 5*time.Millisecond, "a statement with %q was never seen waiting for a lock", fragment)
}

// sessionIsFree says whether nobody holds the session's row.
func (d testDB) sessionIsFree(t *testing.T, hash []byte) bool {
	t.Helper()
	tx, err := d.owner.Begin(t.Context())
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(context.WithoutCancel(t.Context())) }()
	_, err = tx.Exec(t.Context(), `SELECT 1 FROM sessions WHERE token_hash = $1 FOR UPDATE NOWAIT`, hash)
	return err == nil
}

// Everything that ends devices and sessions together takes the member's
// devices before their sessions (docs/tenancy.md, "Remembered devices"), so
// that a sign-in or a removal holding a device and waiting for its session can
// never meet one that holds the session and waits for the device. A removal of
// a member and a password reset wait for a held device without having taken
// the session yet.
func TestEndingAMembersDevicesAndSessionsTakesTheDevicesFirst(t *testing.T) {
	type ender struct {
		name string
		run  func(d testDB, owner, member uuid.UUID) error
	}
	enders := []ender{
		{"a member's removal", func(d testDB, owner, member uuid.UUID) error {
			return d.in(t, func(ctx context.Context) error { return NewMemberRepository().Delete(ctx, member, owner, at) })
		}},
		{"a password reset", func(d testDB, _, member uuid.UUID) error {
			return d.redeem(t, member, resetHash("pat"), "$argon2id$new")
		}},
	}
	for _, e := range enders {
		t.Run(e.name, func(t *testing.T) {
			d := newTestDB(t)
			owner := d.household(t, "a@example.com")
			member, device, session := d.memberWithADeviceAndSession(t)
			require.NoError(t, d.issueReset(t, member, resetHash("pat")))

			// Somebody holds the device, as a sign-in that renews it would.
			holder, err := d.owner.Begin(t.Context())
			require.NoError(t, err)
			_, err = holder.Exec(t.Context(), `SELECT 1 FROM devices WHERE id = $1 FOR UPDATE`, device)
			require.NoError(t, err)

			done := make(chan error, 1)
			go func() { done <- e.run(d, owner, member) }()
			d.waitsForALock(t, "devices")
			assert.True(t, d.sessionIsFree(t, session), "waiting for the device, it holds no session yet")
			require.NoError(t, holder.Commit(t.Context()))
			require.NoError(t, <-done)
			var left int
			require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT count(*) FROM sessions WHERE member_id = $1`, member).Scan(&left))
			assert.Zero(t, left, "and then the session ended")
		})
	}
}
