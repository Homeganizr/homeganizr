package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func inviteHash(label string) []byte { return bytes32("invite " + label) }

// addInvite stores an invite for email, through the application role,
// lasting a week from at.
func (d testDB) addInvite(t *testing.T, email string, hash []byte) store.Invite {
	t.Helper()
	var inv store.Invite
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		inv, err = NewInviteRepository().Create(ctx, store.NewInvite{
			ID: newID(), TokenHash: hash, Name: "Kim", Email: email, At: at, ExpiresAt: at.Add(7 * 24 * time.Hour),
		})
		return err
	}))
	return inv
}

// findByToken looks an invite up as the join screen does.
func (d testDB) findByToken(t *testing.T, hash []byte) (store.Invite, error) {
	t.Helper()
	var inv store.Invite
	err := d.in(t, func(ctx context.Context) error {
		var err error
		inv, err = NewInviteRepository().FindByToken(ctx, hash)
		return err
	})
	return inv, err
}

func TestInviteRepository(t *testing.T) {
	d := newTestDB(t)
	owner := d.household(t, "owner@example.com")
	invites := NewInviteRepository()

	kim := d.addInvite(t, "kim@example.com", inviteHash("kim"))
	assert.Equal(t, "Kim", kim.Name)
	assert.Equal(t, at, kim.SentAt.UTC())
	lee := d.addInvite(t, "lee@example.com", inviteHash("lee"))

	// The same address twice is refused.
	err := d.in(t, func(ctx context.Context) error {
		_, err := invites.Create(ctx, store.NewInvite{ID: newID(), TokenHash: inviteHash("again"), Name: "K", Email: "kim@example.com", At: at, ExpiresAt: at.Add(time.Hour)})
		return err
	})
	assert.ErrorIs(t, err, store.ErrAlreadyInvited)

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := invites.List(ctx)
		require.NoError(t, err)
		require.Len(t, list, 2)
		assert.Equal(t, []uuid.UUID{kim.ID, lee.ID}, []uuid.UUID{list[0].ID, list[1].ID}, "the oldest first")

		// Sending again proposes a new token and end, and answers with the
		// invite as it stands: the link in use, with its own end.
		later := at.Add(time.Hour)
		renewed, err := invites.Propose(ctx, kim.ID, inviteHash("kim2"), later, later.Add(time.Hour))
		require.NoError(t, err)
		assert.Equal(t, at, renewed.SentAt.UTC(), "the earlier link, as sent")
		assert.Equal(t, at.Add(7*24*time.Hour), renewed.ExpiresAt.UTC(), "with its own end")
		assert.Equal(t, at, renewed.CreatedAt.UTC())
		promoted, err := invites.Promote(ctx, kim.ID, inviteHash("kim2"))
		require.NoError(t, err)
		assert.True(t, promoted)
		got, err := invites.Get(ctx, kim.ID)
		require.NoError(t, err)
		assert.Equal(t, later.Add(time.Hour), got.ExpiresAt.UTC())

		_, err = invites.Get(ctx, newID())
		assert.ErrorIs(t, err, store.ErrNotFound)
		_, err = invites.Propose(ctx, newID(), inviteHash("x"), later, later.Add(time.Hour))
		assert.ErrorIs(t, err, store.ErrNotFound)
		assert.ErrorIs(t, invites.Delete(ctx, newID(), owner, at), store.ErrNotFound)
		require.NoError(t, invites.Delete(ctx, lee.ID, owner, at))
		assert.ErrorIs(t, invites.Delete(ctx, lee.ID, owner, at), store.ErrNotFound)
		return nil
	}))

	// The old token finds nothing any more; the new one finds the invite.
	_, err = d.findByToken(t, inviteHash("kim"))
	assert.ErrorIs(t, err, store.ErrNotFound)
	found, err := d.findByToken(t, inviteHash("kim2"))
	require.NoError(t, err)
	assert.Equal(t, kim.ID, found.ID)
	assert.Equal(t, "kim@example.com", found.Email)
}

// Headcount counts the household's members and invites, expired ones
// included.
func TestTheHeadcount(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "owner@example.com")
	headcount := func(email string) store.Headcount {
		t.Helper()
		var c store.Headcount
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			var err error
			c, err = NewInviteRepository().Headcount(ctx, email)
			return err
		}))
		return c
	}

	assert.Equal(t, store.Headcount{People: 1}, headcount("lee@example.com"), "the owner alone")
	d.addInvite(t, "kim@example.com", inviteHash("kim"))
	_, err := d.owner.Exec(t.Context(), `INSERT INTO invites (id, token_hash, email, name, created_at, sent_at, expires_at)
		VALUES ($1, $2, 'old@example.com', 'Old', $3, $3, $4)`, newID(), inviteHash("old"), at.Add(-30*24*time.Hour), at.Add(-23*24*time.Hour))
	require.NoError(t, err)
	assert.Equal(t, store.Headcount{People: 3}, headcount("lee@example.com"), "an expired invite still counts")
	assert.Equal(t, store.Headcount{People: 3, Invited: true}, headcount("kim@example.com"))
	assert.Equal(t, store.Headcount{People: 3, Invited: true}, headcount("old@example.com"))

}

// use uses the invite up with the link whose hash is given.
func (d testDB) use(t *testing.T, id uuid.UUID, hash []byte) (time.Time, error) {
	t.Helper()
	var expiresAt time.Time
	err := d.in(t, func(ctx context.Context) (err error) {
		expiresAt, err = NewInviteRepository().Use(ctx, id, hash)
		return err
	})
	return expiresAt.UTC(), err
}

func TestAnInviteIsUsedOnce(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "owner@example.com")
	inv := d.addInvite(t, "kim@example.com", inviteHash("kim"))
	_, err := d.use(t, inv.ID, inviteHash("other"))
	assert.ErrorIs(t, err, store.ErrNotFound, "another link leaves the invite live")
	_, err = d.use(t, newID(), inviteHash("kim"))
	assert.ErrorIs(t, err, store.ErrNotFound, "another invite")
	expiresAt, err := d.use(t, inv.ID, inviteHash("kim"))
	require.NoError(t, err)
	assert.Equal(t, inv.ExpiresAt.UTC(), expiresAt)
	_, err = d.use(t, inv.ID, inviteHash("kim"))
	assert.ErrorIs(t, err, store.ErrNotFound, "used up")
	assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM invites`))
}

func TestInviteTableRules(t *testing.T) {
	d := newTestDB(t)
	ctx := t.Context()
	d.household(t, "a@example.com")
	insert := `INSERT INTO invites (id, token_hash, email, name, created_at, sent_at, expires_at) VALUES ($1, $2, $3, $4, $5, $5, $6)`
	for name, args := range map[string][]any{
		"an email with capitals": {newID(), inviteHash("1"), "Kim@example.com", "Kim", at, at.Add(time.Hour)},
		"an email with spaces":   {newID(), inviteHash("2"), " kim@example.com", "Kim", at, at.Add(time.Hour)},
		"an empty name":          {newID(), inviteHash("3"), "kim@example.com", "", at, at.Add(time.Hour)},
		"a short hash":           {newID(), []byte("short"), "kim@example.com", "Kim", at, at.Add(time.Hour)},
		"an end before sending":  {newID(), inviteHash("4"), "kim@example.com", "Kim", at, at},
	} {
		_, err := d.owner.Exec(ctx, insert, args...)
		assert.Equal(t, "23514", pgCode(err), name)
	}
	_, err := d.owner.Exec(ctx, `INSERT INTO invites (id, token_hash, email, name, created_at, sent_at, expires_at)
		VALUES ($1, $2, 'kim@example.com', 'Kim', $3, $4, $5)`, newID(), inviteHash("5"), at, at.Add(-time.Second), at.Add(time.Hour))
	assert.Equal(t, "23514", pgCode(err), "sent before it was created")
	d.addInvite(t, "kim@example.com", inviteHash("same"))
	_, err = d.owner.Exec(ctx, insert, newID(), inviteHash("same"), "lee@example.com", "Lee", at, at.Add(time.Hour))
	assert.Equal(t, codeUniqueViolation, pgCode(err), "a token hash is unique")
}

func TestRemovingAMemberThroughTheRepository(t *testing.T) {
	d := newTestDB(t)
	owner := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "lime")
	kimHash := d.session(t, kim, "kim-session")
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewCredentialRepository().Create(ctx, store.Credential{MemberID: kim, Email: "kim@example.com", PasswordHash: "$argon2id$x"}, at)
	}))
	assigned, occ := d.addTask(t, store.TaskFields{Title: "assigned", Schedule: noDate, AssigneeID: &kim})
	_, acted := d.addTask(t, store.TaskFields{Title: "done by Kim", Schedule: noDate})
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewOccurrenceRepository().Close(ctx, acted.ID, store.Action{State: schedule.Done, On: tomorrow, By: &kim, At: at})
	}))
	members := NewMemberRepository()

	// Nobody removes the owner: the database refuses it a second time,
	// whatever the application asks.
	err := d.in(t, func(ctx context.Context) error { return members.Delete(ctx, owner, owner, at) })
	assert.ErrorIs(t, err, store.ErrNotFound)
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM members WHERE id = $1 AND deleted_at IS NULL`, owner))

	// Only the owner removes somebody else.
	lee := d.addMember(t, "Lee", "sky")
	err = d.in(t, func(ctx context.Context) error { return members.Delete(ctx, kim, lee, at) })
	assert.ErrorIs(t, err, store.ErrNotFound)

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := NewTaskRepository().Lock(ctx); err != nil {
			return err
		}
		return members.Delete(ctx, kim, owner, at)
	}))
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM credentials WHERE member_id = $1 AND retired_at = $2`, kim, at))
	assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM sessions WHERE token_hash = $1`, kimHash))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		got, err := NewTaskRepository().Get(ctx, assigned.ID)
		require.NoError(t, err)
		assert.Nil(t, got.AssigneeID, "the task goes on, given to nobody")
		o, err := NewOccurrenceRepository().Get(ctx, occ.ID)
		require.NoError(t, err)
		assert.Equal(t, schedule.Open, o.State)
		done, err := NewOccurrenceRepository().Get(ctx, acted.ID)
		require.NoError(t, err)
		assert.Equal(t, schedule.Done, done.State, "the record stays")
		assert.Nil(t, done.ActedBy, "naming nobody")
		list, err := members.List(ctx)
		require.NoError(t, err)
		require.Len(t, list, 2)
		assert.Equal(t, []uuid.UUID{owner, lee}, []uuid.UUID{list[0].ID, list[1].ID})
		assert.ErrorIs(t, members.Delete(ctx, kim, owner, at), store.ErrNotFound)
		return nil
	}))
}

// While a member completes a task given to them, removing that member waits
// for the completion instead of deadlocking with it: the removal takes the
// task's row before the member's.
func TestRemovingAMemberWaitsForTheirCompletion(t *testing.T) {
	d := newTestDB(t)
	owner := d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "lime")
	task, occ := d.addTask(t, store.TaskFields{Title: "t", Schedule: noDate, AssigneeID: &kim})

	holding := make(chan struct{})
	finish := make(chan struct{})
	completed := make(chan error, 1)
	go func() {
		completed <- d.in(t, func(ctx context.Context) error {
			if _, err := NewTaskRepository().GetForUpdate(ctx, task.ID); err != nil {
				return err
			}
			close(holding)
			<-finish
			return NewOccurrenceRepository().Close(ctx, occ.ID, store.Action{State: schedule.Done, On: tomorrow, By: &kim, At: at})
		})
	}()
	<-holding
	removed := make(chan error, 1)
	go func() {
		removed <- d.in(t, func(ctx context.Context) error {
			if err := NewTaskRepository().Lock(ctx); err != nil {
				return err
			}
			return NewMemberRepository().Delete(ctx, kim, owner, at)
		})
	}()
	// Once the removal waits for the task's row, the completion goes on and
	// needs the member's row, which the removal has not taken.
	require.Eventually(t, func() bool { return lockWaiters(t, d) > 0 }, 5*time.Second, 5*time.Millisecond, "the removal waits for the task's row")
	close(finish)
	require.NoError(t, <-completed)
	require.NoError(t, <-removed)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		o, err := NewOccurrenceRepository().Get(ctx, occ.ID)
		require.NoError(t, err)
		assert.Equal(t, schedule.Done, o.State)
		assert.Nil(t, o.ActedBy)
		return nil
	}))
}

// lockWaiters counts the connections of the application role that wait for a
// lock.
func lockWaiters(t *testing.T, d testDB) int {
	t.Helper()
	return count(t, t.Context(), d.app, `SELECT count(*) FROM pg_stat_activity
		WHERE datname = current_database() AND wait_event_type = 'Lock'`)
}

// Hold waits for a removal under way and then finds no member; a removal
// that starts while a member is held waits until the holder is done.
func TestHoldingAMember(t *testing.T) {
	d := newTestDB(t)
	owner := d.household(t, "a@example.com")
	members := NewMemberRepository()
	hold := func(id uuid.UUID) error {
		return d.in(t, func(ctx context.Context) error { return members.Hold(ctx, id) })
	}
	remove := func(id uuid.UUID, held func()) error {
		return d.in(t, func(ctx context.Context) error {
			if err := NewTaskRepository().Lock(ctx); err != nil {
				return err
			}
			if err := members.Delete(ctx, id, owner, at); err != nil {
				return err
			}
			held()
			return nil
		})
	}

	kim := d.addMember(t, "Kim", "lime")
	require.NoError(t, hold(kim))
	assert.ErrorIs(t, hold(uuid.New()), store.ErrNotFound)

	t.Run("a removal under way is waited for", func(t *testing.T) {
		deleted, commit := make(chan struct{}), make(chan struct{})
		removed := make(chan error, 1)
		go func() { removed <- remove(kim, func() { close(deleted); <-commit }) }()
		<-deleted
		held := make(chan error, 1)
		go func() { held <- hold(kim) }()
		require.Eventually(t, func() bool { return lockWaiters(t, d) > 0 }, 5*time.Second, 5*time.Millisecond)
		close(commit)
		require.NoError(t, <-removed)
		assert.ErrorIs(t, <-held, store.ErrNotFound)
	})

	t.Run("a held member's removal waits", func(t *testing.T) {
		lea := d.addMember(t, "Lea", "sky")
		holding, release := make(chan struct{}), make(chan struct{})
		held := make(chan error, 1)
		go func() {
			held <- d.in(t, func(ctx context.Context) error {
				if err := members.Hold(ctx, lea); err != nil {
					return err
				}
				close(holding)
				<-release
				return nil
			})
		}()
		<-holding
		removed := make(chan error, 1)
		go func() { removed <- remove(lea, func() {}) }()
		require.Eventually(t, func() bool { return lockWaiters(t, d) > 0 }, 5*time.Second, 5*time.Millisecond)
		select {
		case err := <-removed:
			t.Fatalf("the removal went ahead while the member was held: %v", err)
		default:
		}
		close(release)
		require.NoError(t, <-held)
		require.NoError(t, <-removed)
	})
}

func TestTheMembersLockIsBounded(t *testing.T) {
	d := newTestDB(t)
	held := make(chan struct{})
	release := make(chan struct{})
	done := make(chan error, 1)
	go func() {
		done <- d.in(t, func(ctx context.Context) error {
			if err := NewMemberRepository().Lock(ctx); err != nil {
				return err
			}
			close(held)
			<-release
			return nil
		})
	}()
	<-held
	start := time.Now()
	err := d.in(t, func(ctx context.Context) error { return NewMemberRepository().Lock(ctx) })
	assert.ErrorIs(t, err, store.ErrMembersBusy)
	assert.GreaterOrEqual(t, time.Since(start), membersLockWait)
	close(release)
	require.NoError(t, <-done)
	require.NoError(t, d.in(t, func(ctx context.Context) error { return NewMemberRepository().Lock(ctx) }))
}

// A withdrawal under way is waited for: the link is then of no use.
func TestWithdrawalWinsAgainstAWaitingUse(t *testing.T) {
	d := newTestDB(t)
	owner := d.household(t, "owner@example.com")
	hash := inviteHash("waiting")
	invites := NewInviteRepository()
	invite := d.addInvite(t, "kim@example.com", hash)

	marked, commit := make(chan struct{}), make(chan struct{})
	withdrawn := make(chan error, 1)
	go func() {
		withdrawn <- d.in(t, func(ctx context.Context) error {
			if err := invites.Delete(ctx, invite.ID, owner, at); err != nil {
				return err
			}
			close(marked)
			<-commit
			return nil
		})
	}()
	select {
	case <-marked:
	case err := <-withdrawn:
		require.NoError(t, err)
		t.Fatal("withdrawal finished before the commit")
	}
	used := make(chan error, 1)
	go func() {
		_, err := d.use(t, invite.ID, hash)
		used <- err
	}()
	waiting := assert.Eventually(t, func() bool { return lockWaiters(t, d) > 0 }, 5*time.Second, 5*time.Millisecond)
	close(commit)
	require.True(t, waiting, "the join waits for the withdrawal")
	require.NoError(t, <-withdrawn)
	require.ErrorIs(t, <-used, store.ErrNotFound)
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM invites
		WHERE id = $1 AND deleted_by = $2`, invite.ID, owner))

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := invites.Propose(ctx, invite.ID, inviteHash("renew"), at, at.Add(time.Hour))
		require.ErrorIs(t, err, store.ErrNotFound)
		headcount, err := invites.Headcount(ctx, invite.Email)
		require.NoError(t, err)
		assert.Equal(t, store.Headcount{People: 1}, headcount)
		return nil
	}))
}

// A pending link sits beside the link in use: both are found by their hashes
// (the pending one with its own end).
func TestAnInviteHasAPendingLinkBesideTheOneInUse(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "owner@example.com")
	invites := NewInviteRepository()
	inv := d.addInvite(t, "kim@example.com", inviteHash("old"))
	later := at.Add(time.Hour)
	end := later.Add(7 * 24 * time.Hour)

	// Proposing changes nothing about the link in use, and answers with the
	// invite as it stands.
	var proposed store.Invite
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		proposed, err = invites.Propose(ctx, inv.ID, inviteHash("new"), later, end)
		return err
	}))
	assert.True(t, proposed.ExpiresAt.Equal(inv.ExpiresAt), "the end of the link in use")
	assert.True(t, proposed.SentAt.Equal(inv.SentAt))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		got, err := invites.Get(ctx, inv.ID)
		require.NoError(t, err)
		assert.True(t, got.ExpiresAt.Equal(inv.ExpiresAt), "the end of the link in use")
		assert.True(t, got.SentAt.Equal(inv.SentAt))
		return nil
	}))
	byOld, err := d.findByToken(t, inviteHash("old"))
	require.NoError(t, err)
	assert.True(t, byOld.ExpiresAt.Equal(inv.ExpiresAt))
	byNew, err := d.findByToken(t, inviteHash("new"))
	require.NoError(t, err)
	assert.Equal(t, inv.ID, byNew.ID)
	assert.True(t, byNew.ExpiresAt.Equal(end), "the end of the link presented")

	// Dropping a link that is not the pending one does nothing; dropping the
	// pending one forgets it and leaves the link in use.
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		marked, err := invites.FailResend(ctx, inv.ID, inviteHash("not pending"))
		require.NoError(t, err)
		assert.False(t, marked)
		return nil
	}))
	_, err = d.findByToken(t, inviteHash("new"))
	require.NoError(t, err)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		marked, err := invites.FailResend(ctx, inv.ID, inviteHash("new"))
		assert.True(t, marked)
		got, gerr := invites.Get(ctx, inv.ID)
		require.NoError(t, gerr)
		assert.True(t, got.DeliveryFailed)
		return err
	}))
	_, err = d.findByToken(t, inviteHash("new"))
	assert.ErrorIs(t, err, store.ErrNotFound)
	_, err = d.findByToken(t, inviteHash("old"))
	require.NoError(t, err)

	// A later proposal replaces an earlier one that was never promoted, and
	// only the pending link is promoted.
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := invites.Propose(ctx, inv.ID, inviteHash("first"), later, end)
		require.NoError(t, err)
		_, err = invites.Propose(ctx, inv.ID, inviteHash("second"), later, end.Add(time.Hour))
		return err
	}))
	_, err = d.findByToken(t, inviteHash("first"))
	assert.ErrorIs(t, err, store.ErrNotFound, "replaced")
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		ok, err := invites.Promote(ctx, inv.ID, inviteHash("first"))
		require.NoError(t, err)
		assert.False(t, ok, "not the pending link any more")
		ok, err = invites.Promote(ctx, inv.ID, inviteHash("second"))
		require.NoError(t, err)
		assert.True(t, ok)
		ok, err = invites.Promote(ctx, inv.ID, inviteHash("second"))
		require.NoError(t, err)
		assert.False(t, ok, "once")
		got, err := invites.Get(ctx, inv.ID)
		require.NoError(t, err)
		assert.True(t, got.ExpiresAt.Equal(end.Add(time.Hour)))
		assert.True(t, got.SentAt.Equal(later))
		assert.False(t, got.DeliveryFailed, "an accepted send clears the mark")
		return nil
	}))
	_, err = d.findByToken(t, inviteHash("old"))
	assert.ErrorIs(t, err, store.ErrNotFound, "the earlier link stopped working when the new one was promoted")
	_, err = d.findByToken(t, inviteHash("second"))
	require.NoError(t, err)
}

// Either link uses the invite up, so that the other finds nothing, and
// answers with its own end.
func TestEitherLinkOfAnInviteIsUsedOnce(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "owner@example.com")
	inUse, pending := at.Add(7*24*time.Hour), at.Add(time.Hour)
	for _, c := range []struct {
		email, used, other string
		end                time.Time
	}{
		{"kim@example.com", "kim new", "kim old", pending},
		{"lee@example.com", "lee old", "lee new", inUse},
	} {
		name := c.used[:3]
		inv := d.addInvite(t, c.email, inviteHash(name+" old"))
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			_, err := NewInviteRepository().Propose(ctx, inv.ID, inviteHash(name+" new"), at, pending)
			return err
		}))
		_, err := d.use(t, inv.ID, inviteHash("neither"))
		assert.ErrorIs(t, err, store.ErrNotFound)
		end, err := d.use(t, inv.ID, inviteHash(c.used))
		require.NoError(t, err)
		assert.Equal(t, c.end, end)
		_, err = d.use(t, inv.ID, inviteHash(c.other))
		assert.ErrorIs(t, err, store.ErrNotFound, "the invite is used up")
	}
	assert.Zero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM invites`))
}

// The pending link follows the table's rules: all three columns or none, an
// end after its send, a hash of the right length, unique, and not the hash
// of the link in use.
func TestAPendingInviteLinkFollowsTheTableRules(t *testing.T) {
	d := newTestDB(t)
	ctx := t.Context()
	d.household(t, "owner@example.com")
	inv := d.addInvite(t, "kim@example.com", inviteHash("old"))
	for name, set := range map[string]string{
		"a hash alone":         `next_token_hash = sha256('a'::bytea)`,
		"an end alone":         `next_expires_at = now() + interval '1 day'`,
		"a short hash":         `next_token_hash = 'short'::bytea, next_sent_at = now(), next_expires_at = now() + interval '1 day'`,
		"an end before a send": `next_token_hash = sha256('a'::bytea), next_sent_at = now(), next_expires_at = now() - interval '1 day'`,
	} {
		_, err := d.owner.Exec(ctx, `UPDATE invites SET `+set+` WHERE id = $1`, inv.ID)
		assert.Equal(t, "23514", pgCode(err), name)
	}
	_, err := d.owner.Exec(ctx, `UPDATE invites SET next_token_hash = token_hash, next_sent_at = created_at,
		next_expires_at = created_at + interval '1 day' WHERE id = $1`, inv.ID)
	var pgErr *pgconn.PgError
	require.ErrorAs(t, err, &pgErr, "the hash of the link in use")
	assert.Equal(t, "23514", pgErr.Code)
	assert.Equal(t, "invites_next_differs", pgErr.ConstraintName)
	other := d.addInvite(t, "lee@example.com", inviteHash("lee"))
	for _, id := range []uuid.UUID{inv.ID, other.ID} {
		_, err := d.owner.Exec(ctx, `UPDATE invites SET next_token_hash = sha256('same'::bytea), next_sent_at = created_at,
			next_expires_at = created_at + interval '1 day' WHERE id = $1`, id)
		if id == inv.ID {
			require.NoError(t, err)
		} else {
			assert.Equal(t, codeUniqueViolation, pgCode(err), "a pending hash is unique too")
		}
	}
}
