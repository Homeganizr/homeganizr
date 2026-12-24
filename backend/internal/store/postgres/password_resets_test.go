package postgres

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func resetHash(label string) []byte { return bytes32("reset " + label) }

// issueReset stores a link for the member, holding them as the mail worker
// does. The tests' links are made one after the other.
func issueReset(ctx context.Context, member uuid.UUID, hash []byte) error {
	if err := NewMemberRepository().Hold(ctx, member); err != nil {
		return err
	}
	now := time.Now()
	return NewPasswordResetRepository().Create(ctx, store.PasswordReset{MemberID: member, ExpiresAt: now.Add(time.Hour)}, hash, now)
}

func (d testDB) issueReset(t *testing.T, member uuid.UUID, hash []byte) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error { return issueReset(ctx, member, hash) })
}

func (d testDB) findReset(t *testing.T, hash []byte) (store.PasswordReset, error) {
	t.Helper()
	var reset store.PasswordReset
	err := d.in(t, func(ctx context.Context) error {
		var err error
		reset, err = NewPasswordResetRepository().Get(ctx, hash)
		return err
	})
	return reset, err
}

// redeem does what the use of a link does: hold the member, use the link,
// write the new password, delete the member's other links, forget their
// devices and end their sessions.
func redeem(ctx context.Context, member uuid.UUID, hash []byte, passwordHash string) error {
	resets := NewPasswordResetRepository()
	if err := NewMemberRepository().HoldExclusive(ctx, member); err != nil {
		return err
	}
	if _, err := resets.Use(ctx, member, hash); err != nil {
		return err
	}
	if err := NewCredentialRepository().SetPassword(ctx, member, passwordHash, at); err != nil {
		return err
	}
	if err := resets.DeleteAllOf(ctx, member); err != nil {
		return err
	}
	if err := NewDeviceRepository().RemoveAllBut(ctx, member, uuid.Nil, at); err != nil {
		return err
	}
	_, err := NewSessionRepository().DeleteAllOf(ctx, member)
	return err
}

func (d testDB) redeem(t *testing.T, member uuid.UUID, hash []byte, passwordHash string) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error { return redeem(ctx, member, hash, passwordHash) })
}

// supersede deletes the member's links older than the one with hash, holding
// the member as the mail worker does.
func (d testDB) supersede(t *testing.T, member uuid.UUID, hash []byte) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error {
		if err := NewMemberRepository().HoldExclusive(ctx, member); err != nil {
			return err
		}
		return NewPasswordResetRepository().DeleteEarlier(ctx, hash)
	})
}

// addCredential gives the member a sign-in email, as joining does.
func (d testDB) addCredential(t *testing.T, member uuid.UUID, email string) {
	t.Helper()
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewCredentialRepository().Create(ctx, store.Credential{MemberID: member, Email: email, PasswordHash: "$argon2id$member"}, at)
	}))
}

func (d testDB) verifier(t *testing.T, member uuid.UUID) string {
	t.Helper()
	var verifier string
	require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT password_hash FROM credentials WHERE member_id = $1`, member).Scan(&verifier))
	return verifier
}

func (d testDB) resetRows(t *testing.T) int {
	t.Helper()
	return count(t, t.Context(), d.owner, `SELECT count(*) FROM password_resets`)
}

func TestAPasswordResetIsFoundByItsHashOnly(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	hash := resetHash("a")
	made := time.Now().UTC().Truncate(time.Microsecond)
	want := store.PasswordReset{MemberID: sam, ExpiresAt: made.Add(time.Hour)}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewPasswordResetRepository().Create(ctx, want, hash, made)
	}))

	got, err := d.findReset(t, hash)
	require.NoError(t, err)
	assert.Equal(t, sam, got.MemberID)
	assert.True(t, want.ExpiresAt.Equal(got.ExpiresAt))
	_, err = d.findReset(t, resetHash("other"))
	assert.ErrorIs(t, err, store.ErrNotFound)

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		repo := NewPasswordResetRepository()
		require.NoError(t, repo.Delete(ctx, resetHash("other")), "a link already gone is no error")
		return repo.Delete(ctx, hash)
	}))
	assert.Zero(t, d.resetRows(t))
}

// A link lasts at most 24 hours: the table refuses a longer one, whoever
// writes it.
func TestAResetLinkLastsAtMostADay(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	lasting := func(label string, lifetime time.Duration) error {
		return d.in(t, func(ctx context.Context) error {
			return NewPasswordResetRepository().Create(ctx, store.PasswordReset{MemberID: sam, ExpiresAt: at.Add(lifetime)}, resetHash(label), at)
		})
	}
	assert.Equal(t, checkViolation, pgCode(lasting("long", 24*time.Hour+time.Microsecond)))
	assert.Equal(t, checkViolation, pgCode(lasting("over at once", 0)))
	_, err := d.owner.Exec(t.Context(), `INSERT INTO password_resets (token_hash, member_id, created_at, expires_at)
		VALUES ($1, $2, now(), 'infinity')`, resetHash("forever"), sam)
	assert.Equal(t, checkViolation, pgCode(err))
	require.NoError(t, lasting("day", 24*time.Hour))
	assert.Equal(t, 1, d.resetRows(t))
}

// A link works once and for its own member only: its use writes the new
// verifier, ends every session of the member and no one else's, and uses up
// the member's other links with it.
func TestRedeemingAPasswordReset(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "yellow")
	d.addCredential(t, kim, "kim@example.com")
	d.session(t, sam, "a phone")
	d.session(t, sam, "a laptop")
	d.session(t, kim, "kim's phone")
	first, second, kims := resetHash("first"), resetHash("second"), resetHash("kim")
	require.NoError(t, d.issueReset(t, sam, first))
	require.NoError(t, d.issueReset(t, sam, second))
	require.NoError(t, d.issueReset(t, kim, kims))

	assert.ErrorIs(t, d.redeem(t, kim, first, "$argon2id$new"), store.ErrNotFound, "another member's link")
	assert.ErrorIs(t, d.redeem(t, sam, resetHash("unknown"), "$argon2id$new"), store.ErrNotFound)
	assert.Equal(t, checkViolation, pgCode(d.redeem(t, sam, first, "plain text")), "only a verifier")
	assert.Equal(t, 3, d.resetRows(t), "a refusal changes nothing")
	assert.Equal(t, 3, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions`))

	require.NoError(t, d.redeem(t, sam, first, "$argon2id$new"))
	assert.Equal(t, "$argon2id$new", d.verifier(t, sam))
	assert.Equal(t, "$argon2id$member", d.verifier(t, kim), "another member's password stays")
	assert.Zero(t, d.sessionsOf(t, sam))
	assert.Equal(t, 1, d.sessionsOf(t, kim))
	assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM password_resets WHERE member_id = $1`, sam),
		"the member's other links went with it")
	assert.Equal(t, 1, d.resetRows(t), "Kim's link stays")

	assert.ErrorIs(t, d.redeem(t, sam, first, "$argon2id$again"), store.ErrNotFound, "once only")
}

// Using a link says when it runs out, also when that is past: the caller
// judges it, and its refusal rolls the use back.
func TestARedemptionThatFailsKeepsTheLink(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	hash := resetHash("a")
	made := time.Now().UTC().Truncate(time.Microsecond).Add(-2 * time.Hour)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewPasswordResetRepository().Create(ctx, store.PasswordReset{MemberID: sam, ExpiresAt: made.Add(time.Hour)}, hash, made)
	}))
	refused := errors.New("the link has run out")
	require.ErrorIs(t, d.in(t, func(ctx context.Context) error {
		expires, err := NewPasswordResetRepository().Use(ctx, sam, hash)
		require.NoError(t, err)
		assert.True(t, made.Add(time.Hour).Equal(expires))
		return refused
	}), refused)
	assert.Equal(t, 1, d.resetRows(t))
}

// Once a newer link's email was accepted, the member's earlier links go;
// other members' links stay. A removal deletes the member's links.
func TestSupersedingAndRemovalDeleteAMembersLinks(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "yellow")
	old, newer, sams := resetHash("old"), resetHash("newer"), resetHash("owner")
	require.NoError(t, d.issueReset(t, sam, sams))
	require.NoError(t, d.issueReset(t, kim, old))
	require.NoError(t, d.issueReset(t, kim, newer))

	require.NoError(t, d.supersede(t, kim, newer))
	_, err := d.findReset(t, old)
	assert.ErrorIs(t, err, store.ErrNotFound)
	_, err = d.findReset(t, newer)
	require.NoError(t, err)
	_, err = d.findReset(t, sams)
	require.NoError(t, err)

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewMemberRepository().Delete(ctx, kim, sam, at)
	}))
	assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM password_resets WHERE member_id = $1`, kim))
	assert.Equal(t, 1, d.resetRows(t), "the owner's link stays")
}

// The sweep deletes the links that have run out, at most as many as asked,
// and nothing else.
func TestTheSweepDeletesOnlyExpiredResets(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "a@example.com")
	now := time.Now().UTC().Truncate(time.Microsecond)
	for label, expires := range map[string]time.Time{
		"live": now.Add(time.Microsecond), "ended now": now, "ended": now.Add(-time.Minute), "ended long ago": now.Add(-time.Hour),
	} {
		d.exec(t, `INSERT INTO password_resets (token_hash, member_id, created_at, expires_at) VALUES ($1, $2, $3, $4)`,
			resetHash(label), sam, now.Add(-2*time.Hour), expires)
	}
	sweep := func() int64 {
		t.Helper()
		var swept int64
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			var err error
			swept, err = NewPasswordResetRepository().DeleteExpired(ctx, now, 2)
			return err
		}))
		return swept
	}
	assert.Equal(t, int64(2), sweep())
	_, err := d.findReset(t, resetHash("ended now"))
	require.NoError(t, err, "the ones that ended first go first")
	assert.Equal(t, int64(1), sweep())
	assert.Zero(t, sweep())
	_, err = d.findReset(t, resetHash("live"))
	require.NoError(t, err)
}
