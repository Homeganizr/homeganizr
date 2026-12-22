package main

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// What the worker does once the mail server has answered a resent invite:
// retiring the earlier link is retried; a later send replaces the pending
// link; a shutdown during the send forgets it; an address with an account
// never gets a link in place of the earlier one.

// inviteFault, when set, wraps the invites' storage of the app stacks built
// after it.
var inviteFault func(store.InviteRepository) store.InviteRepository

// withInviteFault sets inviteFault for the rest of the test.
func withInviteFault(t *testing.T, wrap func(store.InviteRepository) store.InviteRepository) {
	t.Helper()
	inviteFault = wrap
	t.Cleanup(func() { inviteFault = nil })
}

// failingPromote makes Promote fail its first failures calls (all of them
// when failures is negative), and counts the calls.
type failingPromote struct {
	store.InviteRepository
	failures int32
	calls    atomic.Int32
}

func (f *failingPromote) Promote(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error) {
	n := f.calls.Add(1)
	if f.failures < 0 || n <= f.failures {
		return false, errors.New("database unavailable")
	}
	return f.InviteRepository.Promote(ctx, id, tokenHash)
}

// pendingLinks is how many invites hold a pending link.
func (s appStack) pendingLinks(t *testing.T) int {
	t.Helper()
	var n int
	require.NoError(t, s.superuser.QueryRow(t.Context(), `SELECT count(*) FROM invites WHERE next_token_hash IS NOT NULL`).Scan(&n))
	return n
}

// A failure of the database while the earlier link is retired is tried
// again: the mail server accepted the email, so the new link must take its
// place.
func TestRetiringTheEarlierLinkIsRetried(t *testing.T) {
	flaky := &failingPromote{failures: 1}
	withInviteFault(t, func(r store.InviteRepository) store.InviteRepository {
		flaky.InviteRepository = r
		return flaky
	})
	s, _ := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim@example.com")
	first := inviteToken(t, s.mailbox.receive(t))

	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	second := inviteToken(t, s.mailbox.receive(t))

	s.waitUntilRetired(t, first)
	assert.Equal(t, int32(2), flaky.calls.Load(), "one failure, then it went through")
	assert.Empty(t, s.logs.AtLevel("ERROR"), "a retry that works is not an error")
	assert.Zero(t, s.pendingLinks(t))
	joinRefused(t, s, first)
	s.join(t, second, testPassword)
}

// When the earlier link cannot be retired at all, the failure is logged at
// Error, with nothing that opens the invite, and the two links stay as they
// were: either one joins, and joining uses the invite up, so the other
// never works.
func TestAnEarlierLinkThatCannotBeRetiredIsLoggedAndTheTwoLinksAreNeverBothAccepted(t *testing.T) {
	flaky := &failingPromote{failures: -1}
	withInviteFault(t, func(r store.InviteRepository) store.InviteRepository {
		flaky.InviteRepository = r
		return flaky
	})
	s, _ := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	kim := ada.invite(t, "Kim", "kim@example.com")
	kimFirst := inviteToken(t, s.mailbox.receive(t))
	lee := ada.invite(t, "Lee", "lee@example.com")
	leeFirst := inviteToken(t, s.mailbox.receive(t))

	s.clock.Advance(time.Minute)
	ada.resend(t, kim.Id)
	kimSecond := inviteToken(t, s.mailbox.receive(t))
	ada.resend(t, lee.Id)
	leeSecond := inviteToken(t, s.mailbox.receive(t))
	require.Eventually(t, func() bool { return len(s.logs.Find("earlier invite link not retired")) == 2 }, 10*time.Second, 5*time.Millisecond)

	assert.Equal(t, int32(8), flaky.calls.Load(), "four attempts each, then it gave up")
	logged := s.logs.Find("earlier invite link not retired")
	for _, line := range logged {
		assert.Equal(t, "ERROR", line.Level)
	}
	text := s.logs.Text()
	for _, secret := range []string{kimFirst, kimSecond, leeFirst, leeSecond} {
		assert.NotContains(t, text, secret)
	}

	assert.Equal(t, 1, s.linkRows(t, kimFirst))
	assert.Equal(t, 1, s.linkRows(t, leeFirst))
	s.join(t, kimFirst, testPassword)
	joinRefused(t, s, kimSecond)
	s.join(t, leeSecond, testPassword)
	joinRefused(t, s, leeFirst)
}

// Sending again while the first resend's email is still unanswered replaces
// the pending link: the first email's link, if the mail server accepts it
// later, does not work, and the earlier link keeps working until the second
// email is accepted.
func TestASecondResendWhileTheFirstEmailIsUnansweredReplacesItsLink(t *testing.T) {
	s, sender := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim@example.com")
	first := inviteToken(t, s.mailbox.receive(t))

	release := sender.holdMail()
	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	second := inviteToken(t, sender.heldMail(t))
	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	assert.Equal(t, 1, s.pendingLinks(t), "one pending link, the newer")
	assert.Equal(t, 1, s.linkRows(t, first))

	release()
	assert.Equal(t, second, inviteToken(t, s.mailbox.receive(t)), "the first of the two emails reaches the mailbox first, with its own link")
	third := inviteToken(t, s.mailbox.receive(t))
	require.NotEqual(t, second, third)

	s.waitUntilRetired(t, first)
	assert.Zero(t, s.pendingLinks(t))
	joinRefused(t, s, first)
	joinRefused(t, s, second)
	s.join(t, third, testPassword)
}

// A shutdown while the mail server has not answered ends the send without
// an answer: the pending link is forgotten, and the earlier link keeps
// working with its own end.
func TestAShutdownDuringTheSendKeepsTheEarlierLink(t *testing.T) {
	s, sender := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim@example.com")
	first := inviteToken(t, s.mailbox.receive(t))

	sender.holdMail()
	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	second := inviteToken(t, sender.heldMail(t))
	assert.Equal(t, 1, s.pendingLinks(t))

	s.stopMail()

	assert.Zero(t, s.pendingLinks(t), "the pending link was forgotten")
	assert.Equal(t, 1, s.linkRows(t, first), "the earlier link is still the invite's")
	assert.Equal(t, inv.ExpiresAt, ada.invites(t)[0].ExpiresAt, "with its own end")
	joinRefused(t, s, second)
	_, me := s.join(t, first, testPassword)
	assert.Equal(t, "Kim", me.Member.Name)
}

// The owner sees no difference between an address that has an account and
// one that has none: after a resend, the list's end moves forward and
// invites.changed is published in both cases, one email goes out in both,
// and only its content differs (the note for an account has no link). Such
// an invite cannot be joined with either of its links.
func TestAResendLooksTheSameToTheOwnerWhetherOrNotTheAddressHasAnAccount(t *testing.T) {
	sender := newResendSender()
	cfg := liveConfig()
	s := serveLive(t, newAppStackSending(t, cfg, cheapHashing, sender.mailbox, sender), cfg.HTTP)
	s.alignInviteClock(t)
	adaCookie := s.createHousehold(t, "ada@example.com", "en")
	ada := membersAPI{s.appStack, adaCookie}
	free := ada.invite(t, "Kim", "free@example.com")
	freeFirst := inviteToken(t, s.mailbox.receive(t))
	taken := ada.invite(t, "Lee", "taken@example.com")
	takenFirst := inviteToken(t, s.mailbox.receive(t))
	s.createHousehold(t, "taken@example.com", "en") // an account, after the invite
	live := s.open(t, adaCookie)

	endOf := func(id uuid.UUID) time.Time {
		for _, inv := range ada.invites(t) {
			if inv.Id == id {
				return inv.ExpiresAt.UTC()
			}
		}
		t.Fatal("the invite is not listed")
		return time.Time{}
	}
	var results []string
	var notes []mail.Message
	for _, id := range []uuid.UUID{free.Id, taken.Id} {
		s.clock.Advance(time.Minute)
		newEnd := s.clock.Now().Add(7 * 24 * time.Hour)
		ada.resend(t, id)
		notes = append(notes, s.mailbox.receive(t))
		msg := live.next(t)
		assert.Equal(t, string(events.TypeInvitesChanged), msg.typ)
		assert.Equal(t, newEnd, endOf(id), "the list's end moved forward")
		results = append(results, msg.typ)
		noMail(t, s.mailbox)
	}
	assert.Equal(t, results[0], results[1], "the same event for both")
	assert.NotEmpty(t, notes[0].Link)
	assert.Empty(t, notes[1].Link, "the note for an account has no link")
	assert.Zero(t, s.pendingLinks(t))

	// The earlier link of each is retired alike. The address with an account
	// cannot join anyway; the other joins with its new link.
	for _, token := range []string{freeFirst, takenFirst} {
		assert.Zero(t, s.linkRows(t, token))
		joinRefused(t, s.appStack, token)
	}
	s.join(t, inviteToken(t, notes[0]), testPassword)
}
