package postgres

import (
	"context"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// These tests run two transactions against each other on one member, in a
// chosen order: the first holds its locks, uncommitted, until the second
// waits for one of them, and then commits.

// heldTx runs fn in a transaction that do opens, in a goroutine, and keeps
// that transaction open after fn returns until the returned commit is
// called. commit returns the transaction's error.
func heldTx(t *testing.T, do func(ctx context.Context, fn func(ctx context.Context) error) error, fn func(ctx context.Context) error) (commit func() error) {
	t.Helper()
	ran, release, done := make(chan error, 1), make(chan struct{}), make(chan error, 1)
	go func() {
		done <- do(context.WithoutCancel(t.Context()), func(ctx context.Context) error {
			err := fn(ctx)
			ran <- err
			if err != nil {
				return err
			}
			<-release
			return nil
		})
	}()
	require.NoError(t, <-ran)
	var once sync.Once
	commit = func() error {
		once.Do(func() { close(release) })
		return <-done
	}
	// A test that fails before committing still ends the transaction, so
	// the pool can close.
	t.Cleanup(func() { once.Do(func() { close(release) }) })
	return commit
}

// hold runs a statement in a transaction of the owner role that stays open
// until the returned commit is called.
func (d testDB) hold(t *testing.T, sql string, args ...any) (commit func() error) {
	t.Helper()
	return heldTx(t, func(ctx context.Context, fn func(ctx context.Context) error) error {
		return pgx.BeginFunc(ctx, d.owner, func(tx pgx.Tx) error {
			if _, err := tx.Exec(ctx, sql, args...); err != nil {
				return err
			}
			return fn(ctx)
		})
	}, func(context.Context) error { return nil })
}

// inBackground runs fn in a goroutine and returns its error once done.
func inBackground(fn func() error) <-chan error {
	done := make(chan error, 1)
	go func() { done <- fn() }()
	return done
}

// waitsForALock waits until n connections wait for a lock.
func waitsForALock(t *testing.T, d testDB, n int, what string) {
	t.Helper()
	require.Eventually(t, func() bool { return lockWaiters(t, d) >= n }, 5*time.Second, 5*time.Millisecond, what)
}

// finished returns the error done delivers, failing the test if it takes
// too long.
func finished(t *testing.T, done <-chan error) error {
	t.Helper()
	select {
	case err := <-done:
		return err
	case <-time.After(10 * time.Second):
		t.Fatal("the transaction did not finish")
		return nil
	}
}

// signingIn is what a sign-in does in its transaction once the password was
// checked against verifier: hold the member, hold the credential if its
// verifier is still the one checked, and create a device and the session on
// it.
func signingIn(member uuid.UUID, verifier string, session []byte) func(ctx context.Context) error {
	return func(ctx context.Context) error {
		if err := NewMemberRepository().HoldExclusive(ctx, member); err != nil {
			return err
		}
		if err := NewCredentialRepository().HoldVerifier(ctx, member, verifier); err != nil {
			return err
		}
		device := newID()
		if err := NewDeviceRepository().Create(ctx, store.NewDevice{
			ID: device, MemberID: member, MarkerHash: bytes32(device.String()), Browser: "firefox", System: "linux", At: at,
		}); err != nil {
			return err
		}
		return NewSessionRepository().Create(ctx, store.Session{
			TokenHash: session, MemberID: member, DeviceID: device, CreatedAt: at, LastUsedAt: at, ExpiresAt: at.Add(24 * time.Hour),
		})
	}
}

func sessionHash(label string) []byte { return bytes32("session " + label) }

// session signs the member in on a device of its own, and returns the
// session's hash.
func (d testDB) session(t *testing.T, member uuid.UUID, label string) []byte {
	t.Helper()
	device, _ := d.device(t, member, label)
	hash := sessionHash(label)
	d.insertSession(t, member, device, hash, time.Now(), time.Now().Add(24*time.Hour))
	return hash
}

func (d testDB) sessionsOf(t *testing.T, member uuid.UUID) int {
	t.Helper()
	return count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions WHERE member_id = $1`, member)
}

// A sign-in that checked the old password and holds the credential makes a
// reset wait: once the sign-in commits, the reset writes the new password
// and ends that session with the others. No session made from the old
// password outlives the reset.
func TestAResetWaitsForASignInUnderWayAndEndsItsSession(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	link := resetHash("a")
	require.NoError(t, d.issueReset(t, member, link))

	commit := heldTx(t, NewTransactor(d.app).Do, signingIn(member, "$argon2id$x", sessionHash("old password")))
	reset := inBackground(func() error { return d.redeem(t, member, link, "$argon2id$new") })
	waitsForALock(t, d, 1, "the reset waits for the sign-in")
	require.NoError(t, commit())
	require.NoError(t, finished(t, reset))
	assert.Zero(t, d.sessionsOf(t, member), "the sign-in's session ended with the reset")
}

// A sign-in that checked the old password while a reset is under way waits
// for the reset, then sees the new verifier and makes no session.
func TestASignInWaitsForAResetUnderWayAndIsRefused(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	link := resetHash("a")
	require.NoError(t, d.issueReset(t, member, link))

	commit := heldTx(t, NewTransactor(d.app).Do, func(ctx context.Context) error {
		return redeem(ctx, member, link, "$argon2id$new")
	})
	signIn := inBackground(func() error {
		return d.in(t, signingIn(member, "$argon2id$x", sessionHash("old password")))
	})
	waitsForALock(t, d, 1, "the sign-in waits for the reset")
	require.NoError(t, commit())
	assert.ErrorIs(t, finished(t, signIn), store.ErrNotFound, "the verifier changed: refused")
	assert.Zero(t, d.sessionsOf(t, member))

	// The new verifier is held as any other.
	require.NoError(t, d.in(t, signingIn(member, "$argon2id$new", sessionHash("new password"))))
	assert.Equal(t, 1, d.sessionsOf(t, member))
}

// Retiring a member's earlier links and using one of their links take turns
// on the member, so they never deadlock on the links. The member has links
// C, A and B, created in that order; using A and retiring B's earlier links
// both start while a sign-in holds the member. Each then does its whole work,
// one after the other.
func TestRetiringLinksAndUsingOneTakeTurns(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	c, linkA, b := resetHash("c"), resetHash("a"), resetHash("b")
	for _, h := range [][]byte{c, linkA, b} {
		require.NoError(t, d.issueReset(t, member, h))
	}

	commit := heldTx(t, NewTransactor(d.app).Do, signingIn(member, "$argon2id$x", sessionHash("phone")))
	reset := inBackground(func() error { return d.redeem(t, member, linkA, "$argon2id$new") })
	waitsForALock(t, d, 1, "the reset waits for the sign-in")
	supersede := inBackground(func() error { return d.supersede(t, member, b) })
	waitsForALock(t, d, 2, "retiring waits too")
	require.NoError(t, commit())
	require.NoError(t, finished(t, reset), "the reset is never a deadlock's victim")
	require.NoError(t, finished(t, supersede))
	assert.Zero(t, d.resetRows(t))
	assert.Zero(t, d.sessionsOf(t, member))
	assert.Equal(t, "$argon2id$new", d.verifier(t, member))
}

// Retiring the links earlier than one never touches a newer one: of two
// links, the older one's email may be accepted after the newer one was
// stored, or after the newer one's email was accepted.
func TestRetiringKeepsNewerLinks(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	live := func(hash []byte) bool {
		t.Helper()
		_, err := d.findReset(t, hash)
		return err == nil
	}

	older, newer := resetHash("older"), resetHash("newer")
	require.NoError(t, d.issueReset(t, member, older))
	require.NoError(t, d.issueReset(t, member, newer))
	require.NoError(t, d.supersede(t, member, older))
	assert.True(t, live(newer), "the older email accepted first retires nothing")
	assert.True(t, live(older))
	require.NoError(t, d.supersede(t, member, newer))
	assert.False(t, live(older))
	assert.True(t, live(newer))

	// The newer email accepted first: the older link goes, and its own
	// acceptance afterwards finds it gone.
	third := resetHash("third")
	require.NoError(t, d.issueReset(t, member, third))
	require.NoError(t, d.supersede(t, member, third))
	require.NoError(t, d.supersede(t, member, newer))
	assert.True(t, live(third))
	assert.Equal(t, 1, d.resetRows(t))
}

// A link being made while its member is being removed: if the removal holds
// the member first, the link waits for it and is then not made; if the link
// holds the member first, the removal waits for it and then deletes it.
func TestALinkRacingTheRemovalOfItsMember(t *testing.T) {
	remove := func(owner, kim uuid.UUID) func(ctx context.Context) error {
		return func(ctx context.Context) error {
			if err := NewTaskRepository().Lock(ctx); err != nil {
				return err
			}
			return NewMemberRepository().Delete(ctx, kim, owner, at)
		}
	}
	setUp := func(t *testing.T) (testDB, uuid.UUID, uuid.UUID) {
		t.Helper()
		d := newTestDB(t)
		owner := d.household(t, "a@example.com")
		kim := d.addMember(t, "Kim", "yellow")
		d.addCredential(t, kim, "kim@example.com")
		return d, owner, kim
	}

	t.Run("the removal first", func(t *testing.T) {
		d, owner, kim := setUp(t)
		commit := heldTx(t, NewTransactor(d.app).Do, remove(owner, kim))
		issued := inBackground(func() error { return d.issueReset(t, kim, resetHash("kim")) })
		waitsForALock(t, d, 1, "the link waits for the removal")
		require.NoError(t, commit())
		assert.ErrorIs(t, finished(t, issued), store.ErrNotFound)
		assert.Zero(t, d.resetRows(t), "no link for a removed member")
	})

	t.Run("the link first", func(t *testing.T) {
		d, owner, kim := setUp(t)
		commit := heldTx(t, NewTransactor(d.app).Do, func(ctx context.Context) error { return issueReset(ctx, kim, resetHash("kim")) })
		removed := inBackground(func() error { return d.in(t, remove(owner, kim)) })
		waitsForALock(t, d, 1, "the removal waits for the link")
		require.NoError(t, commit())
		require.NoError(t, finished(t, removed))
		assert.Zero(t, d.resetRows(t), "the removal deleted the link")
	})
}

// The session sweep passes over any session that another transaction holds
// and never waits, so whichever of a reset and the sweep gets in first,
// neither waits for the other while holding a session the other needs:
// neither is cancelled as a deadlock's victim, and every session of the
// member ends. The member has two expired sessions.
func TestAResetAndTheSessionSweepDoNotDeadlock(t *testing.T) {
	setUp := func(t *testing.T) (d testDB, member uuid.UUID, link, first, second []byte) {
		t.Helper()
		d = newTestDB(t)
		member = d.household(t, "a@example.com")
		link = resetHash("a")
		require.NoError(t, d.issueReset(t, member, link))
		first, second = make([]byte, 32), make([]byte, 32)
		second[0] = 1 // a reset takes the sessions in the order of their hashes
		for i, hash := range [][]byte{first, second} {
			device, _ := d.device(t, member, []string{"phone", "laptop"}[i])
			d.insertSession(t, member, device, hash, time.Now().Add(-time.Hour), time.Now().Add(-time.Minute))
		}
		return d, member, link, first, second
	}

	// A request holds the first session, so the reset waits for it. The sweep
	// meanwhile deletes the second and returns, passing over the first, and
	// the reset ends the first once the request lets go.
	t.Run("the reset first", func(t *testing.T) {
		d, member, link, first, second := setUp(t)
		commit := d.hold(t, `SELECT 1 FROM sessions WHERE token_hash = $1 FOR UPDATE`, first)
		reset := inBackground(func() error { return d.redeem(t, member, link, "$argon2id$new") })
		waitsForALock(t, d, 1, "the reset waits for the session held")

		swept, err := d.sweepSessions(t)
		require.NoError(t, err, "the sweep does not wait for the session held, and is not cancelled")
		assert.Equal(t, int64(1), swept, "the sweep deleted the session no one held")
		assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions WHERE token_hash = $1`, second))

		require.NoError(t, commit())
		require.NoError(t, finished(t, reset), "the reset is not cancelled")
		assert.Zero(t, d.sessionsOf(t, member), "the reset ended the session the sweep passed over")
		assert.Zero(t, d.resetRows(t), "the link was used")
	})

	// The sweep holds both sessions, deleting them; the reset waits for it
	// and, once the sweep commits, finds no session left to end.
	t.Run("the sweep first", func(t *testing.T) {
		d, member, link, _, _ := setUp(t)
		var swept int64
		commit := heldTx(t, NewTransactor(d.app).Do, func(ctx context.Context) error {
			var err error
			swept, err = NewSessionRepository().DeleteExpired(ctx, time.Now(), 1000)
			return err
		})
		assert.Equal(t, int64(2), swept)
		reset := inBackground(func() error { return d.redeem(t, member, link, "$argon2id$new") })
		waitsForALock(t, d, 1, "the reset waits for the sessions the sweep is deleting")
		require.NoError(t, commit(), "the sweep is not cancelled")
		require.NoError(t, finished(t, reset), "the reset is not cancelled")
		assert.Zero(t, d.sessionsOf(t, member))
		assert.Zero(t, d.resetRows(t), "the link was used")
	})
}

// An expired session that a request which still found it live is renewing
// ends with the reset too: the reset waits for the renewal and then deletes
// the session, rather than passing over one that is about to last another
// 30 days.
func TestAResetEndsAnExpiredSessionBeingRenewed(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	link := resetHash("a")
	require.NoError(t, d.issueReset(t, member, link))
	renewed := d.session(t, member, "renewed")
	d.exec(t, `UPDATE sessions SET expires_at = now() - interval '1 second'`)

	commit := d.hold(t, `UPDATE sessions SET last_used_at = now(), expires_at = now() + interval '30 days' WHERE token_hash = $1`, renewed)
	reset := inBackground(func() error { return d.redeem(t, member, link, "$argon2id$new") })
	waitsForALock(t, d, 1, "the reset waits for the renewal")
	require.NoError(t, commit())
	require.NoError(t, finished(t, reset))
	assert.Zero(t, d.sessionsOf(t, member), "the renewed session ended with the reset")
}
