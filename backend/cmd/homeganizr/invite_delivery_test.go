package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// An invite whose latest "Send again" the mail server did not accept says so
// in the owner's list, until a later send is accepted. A first invite never
// does.

// answeredSender is resendSender, except that, when manual is set, each email
// waits for the test's verdict.
type answeredSender struct {
	*resendSender
	manual atomic.Bool
	panics atomic.Bool
	asked  chan heldMail
}

// heldMail is an email the mail server has not answered for yet: verdict
// says whether it accepts it.
type heldMail struct{ verdict chan<- bool }

const panicMarker = "SECRET-HOUSEHOLD-TITLE"

func (a *answeredSender) Send(ctx context.Context, m mail.Message) error {
	if a.panics.Load() {
		panic(panicMarker)
	}
	if !a.manual.Load() {
		return a.resendSender.Send(ctx, m)
	}
	verdict := make(chan bool)
	a.asked <- heldMail{verdict}
	select {
	case ok := <-verdict:
		if !ok {
			return errors.New("550 mailbox refused")
		}
		return a.mailbox.Send(ctx, m)
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (a *answeredSender) next(t *testing.T) heldMail {
	t.Helper()
	select {
	case m := <-a.asked:
		return m
	case <-time.After(5 * time.Second):
		t.Fatal("the email did not reach the mail server")
		return heldMail{}
	}
}

func newDeliveryStack(t *testing.T) (liveStack, *answeredSender, membersAPI) {
	t.Helper()
	sender := &answeredSender{resendSender: newResendSender(), asked: make(chan heldMail, 16)}
	cfg := liveConfig()
	s := serveLive(t, newAppStackSending(t, cfg, cheapHashing, sender.mailbox, sender), cfg.HTTP)
	s.alignInviteClock(t)
	return s, sender, membersAPI{s.appStack, s.createHousehold(t, "ada@example.com", "en")}
}

// failed is the delivery_failed of the listed invite.
func (a membersAPI) failed(t *testing.T, id uuid.UUID) bool {
	t.Helper()
	for _, inv := range a.invites(t) {
		if inv.Id == id {
			return inv.DeliveryFailed
		}
	}
	t.Fatal("the invite is not listed")
	return false
}

func (s liveStack) failures(t *testing.T, n int) {
	t.Helper()
	require.Eventually(t, func() bool { return len(s.logs.Find("invite delivery failed")) == n }, 5*time.Second, 5*time.Millisecond)
}

func TestARefusedResendMarksTheInviteUntilALaterSendIsAccepted(t *testing.T) {
	t.Parallel()
	s, sender, ada := newDeliveryStack(t)
	inv := ada.invite(t, "Kim", "kim@example.com")
	assert.False(t, inv.DeliveryFailed)
	first := inviteToken(t, s.mailbox.receive(t))
	live := s.open(t, ada.cookie)

	sender.refuse.Store(true)
	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ, "the mark is told")
	assert.True(t, ada.failed(t, inv.Id))
	assert.Equal(t, 1, s.linkRows(t, first), "the link already sent is kept")
	assert.NotContains(t, s.logs.Text(), "kim@example.com")
	assert.Zero(t, s.pendingLinks(t))

	// Sending again does not clear the mark before the mail server answers.
	sender.refuse.Store(false)
	sender.manual.Store(true)
	s.clock.Advance(time.Minute)
	assert.True(t, ada.resend(t, inv.Id).DeliveryFailed)
	held := sender.next(t)
	assert.True(t, ada.failed(t, inv.Id))
	held.verdict <- true
	assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)
	assert.False(t, ada.failed(t, inv.Id))
}

// A first invite is never marked, not even when the mail server refuses its
// email.
func TestARefusedFirstInviteIsNotMarked(t *testing.T) {
	t.Parallel()
	s, sender, ada := newDeliveryStack(t)
	live := s.open(t, ada.cookie)
	sender.refuse.Store(true)
	refused := ada.invite(t, "Lee", "refused@example.com")
	s.failures(t, 1)
	assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ, "one event for the new invite")
	s.noMail(t) // the delivery is over
	assert.False(t, refused.DeliveryFailed)
	assert.False(t, ada.failed(t, refused.Id))

	text := s.logs.Text()
	assert.NotContains(t, text, "refused@example.com")
	assert.NotContains(t, text, "\"Lee\"")
}

// The failure of a send that a newer one has taken the place of marks
// nothing: the newer one decides.
func TestAStaleFailureDoesNotMark(t *testing.T) {
	t.Parallel()
	s, sender, ada := newDeliveryStack(t)
	inv := ada.invite(t, "Kim", "kim@example.com").Id
	s.mailbox.receive(t)
	sender.manual.Store(true)
	s.clock.Advance(time.Minute)
	ada.resend(t, inv)
	older := sender.next(t)
	s.clock.Advance(time.Minute)
	ada.resend(t, inv)
	newer := sender.next(t)

	older.verdict <- false
	s.failures(t, 1)
	assert.False(t, ada.failed(t, inv), "a newer send is pending")
	assert.Equal(t, 1, s.pendingLinks(t), "and keeps its link")

	newer.verdict <- true
	require.Eventually(t, func() bool { return s.pendingLinks(t) == 0 }, 5*time.Second, 5*time.Millisecond)
	assert.False(t, ada.failed(t, inv))
}

// The mark says nothing about whether the address has an account: both are
// marked, with the same event, and both cleared.
func TestTheDeliveryMarkIsTheSameWhetherOrNotTheAddressHasAnAccount(t *testing.T) {
	t.Parallel()
	s, sender, ada := newDeliveryStack(t)
	free := ada.invite(t, "Kim", "free@example.com")
	s.mailbox.receive(t)
	taken := ada.invite(t, "Lee", "taken@example.com")
	s.mailbox.receive(t)
	s.addressGetsAnAccount(t, ada, "taken@example.com")
	live := s.open(t, ada.cookie)

	sender.refuse.Store(true)
	s.clock.Advance(time.Minute)
	for _, id := range []uuid.UUID{free.Id, taken.Id} {
		assert.False(t, ada.resend(t, id).DeliveryFailed)
		assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)
		assert.True(t, ada.failed(t, id))
	}

	sender.refuse.Store(false)
	s.clock.Advance(time.Minute)
	for _, id := range []uuid.UUID{free.Id, taken.Id} {
		ada.resend(t, id)
		s.mailbox.receive(t)
		assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)
		assert.False(t, ada.failed(t, id))
	}
}

// A worker that stops during a send or before it, and an address that cannot
// be looked up, leave an invite sent again marked like a refusal; a first
// invite stays unmarked.
func TestAResendNotHandedOverMarksTheInvite(t *testing.T) {
	t.Parallel()
	// sent is an invite whose first email is delivered, a minute ago, so that
	// it can be sent again.
	sent := func(t *testing.T, s liveStack, ada membersAPI, name, email string) uuid.UUID {
		t.Helper()
		inv := ada.invite(t, name, email)
		s.mailbox.receive(t)
		return inv.Id
	}
	// holdWorkers keeps every worker busy with a first invite, and leaves the
	// household one of them, to have room for more.
	holdWorkers := func(t *testing.T, sender *answeredSender, ada membersAPI) (invite uuid.UUID, held heldMail) {
		t.Helper()
		sender.manual.Store(true)
		for i := range service.MailWorkers {
			if i > 0 {
				ada.withdraw(t, invite)
			}
			invite = ada.invite(t, "Max", fmt.Sprintf("max%d@example.com", i)).Id
			held = sender.next(t)
		}
		return invite, held
	}
	t.Run("the worker is stopping", func(t *testing.T) {
		t.Parallel()
		s, sender, ada := newDeliveryStack(t)
		kim := sent(t, s, ada, "Kim", "kim@example.com")
		sender.manual.Store(true)
		s.clock.Advance(time.Minute)
		ada.resend(t, kim)
		sender.next(t)
		s.stopMail()
		assert.True(t, ada.failed(t, kim))
		assert.Zero(t, s.pendingLinks(t))
	})
	t.Run("the worker stops with emails waiting", func(t *testing.T) {
		t.Parallel()
		s, sender, ada := newDeliveryStack(t)
		kim := sent(t, s, ada, "Kim", "kim@example.com")
		lastHeld, _ := holdWorkers(t, sender, ada)
		s.clock.Advance(time.Minute)
		ada.resend(t, kim)
		lee := ada.invite(t, "Lee", "lee@example.com")
		require.Equal(t, 1, s.pendingLinks(t))

		s.stopMail()
		assert.True(t, ada.failed(t, kim), "a waiting resend")
		assert.False(t, ada.failed(t, lastHeld), "a first invite being sent")
		assert.False(t, ada.failed(t, lee.Id), "a waiting first invite")
		assert.Zero(t, s.pendingLinks(t))
		assert.Empty(t, sender.asked, "nothing is sent while stopping")
		s.noMail(t)
	})
	t.Run("the account lookup fails", func(t *testing.T) {
		t.Parallel()
		s, sender, ada := newDeliveryStack(t)
		kim := sent(t, s, ada, "Kim", "kim@example.com")
		_, held := holdWorkers(t, sender, ada)
		s.clock.Advance(time.Minute)
		ada.resend(t, kim) // waits in the queue
		lee := ada.invite(t, "Lee", "lee@example.com")
		rename := func(from, to string) {
			_, err := s.superuser.Exec(t.Context(), `ALTER TABLE `+from+` RENAME TO `+to)
			require.NoError(t, err)
		}
		rename("credentials", "credentials_away")
		held.verdict <- true
		s.failures(t, 2)
		rename("credentials_away", "credentials")
		assert.True(t, ada.failed(t, kim))
		assert.False(t, ada.failed(t, lee.Id))
	})
}

// A delivery that panics is a delivery that failed: an invite sent again is
// marked, a first invite is not, the value is in no line, and the worker
// carries on.
func TestAPanicInADeliveryMarksAResendAndKeepsTheWorker(t *testing.T) {
	t.Parallel()
	s, sender, ada := newDeliveryStack(t)
	kim := ada.invite(t, "Kim", "kim@example.com")
	s.mailbox.receive(t)
	sender.panics.Store(true)
	lee := ada.invite(t, "Lee", "lee@example.com")
	s.failures(t, 1)
	s.clock.Advance(time.Minute)
	ada.resend(t, kim.Id)
	s.failures(t, 2)
	require.Eventually(t, func() bool { return ada.failed(t, kim.Id) }, 5*time.Second, 5*time.Millisecond)
	assert.False(t, ada.failed(t, lee.Id))
	assert.Len(t, s.logs.Find("panic in handler"), 2)
	assert.NotContains(t, s.logs.Text(), panicMarker)

	sender.panics.Store(false)
	require.Equal(t, http.StatusCreated, ada.do(t, http.MethodPost, "/api/v1/invites", inviteBody(t, "Max", "max@example.com")).Code)
	s.mailbox.receive(t)
}
