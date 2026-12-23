package main

import (
	"context"
	"errors"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
)

// An invite whose latest "Send again" the mail server did not accept says so
// in the owner's list, until a later send is accepted. A first invite never
// does.

// answeredSender is resendSender, except that, when manual is set, each email
// waits for the test's verdict (true: accepted).
type answeredSender struct {
	*resendSender
	manual   atomic.Bool
	panics   atomic.Bool
	asked    chan mail.Message
	verdicts chan bool
}

const panicMarker = "SECRET-HOUSEHOLD-TITLE"

func (a *answeredSender) Send(ctx context.Context, m mail.Message) error {
	if a.panics.Load() {
		panic(panicMarker)
	}
	if !a.manual.Load() {
		return a.resendSender.Send(ctx, m)
	}
	a.asked <- m
	select {
	case ok := <-a.verdicts:
		if !ok {
			return errors.New("550 mailbox refused")
		}
		return a.mailbox.Send(ctx, m)
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (a *answeredSender) next(t *testing.T) mail.Message {
	t.Helper()
	select {
	case m := <-a.asked:
		return m
	case <-time.After(5 * time.Second):
		t.Fatal("the email did not reach the mail server")
		return mail.Message{}
	}
}

func newDeliveryStack(t *testing.T) (liveStack, *answeredSender, membersAPI) {
	t.Helper()
	sender := &answeredSender{resendSender: newResendSender(), asked: make(chan mail.Message, 16), verdicts: make(chan bool)}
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
	sender.next(t)
	assert.True(t, ada.failed(t, inv.Id))
	sender.verdicts <- true
	assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)
	assert.False(t, ada.failed(t, inv.Id))
}

// A first invite is never marked: refused, it looks in the owner's list like
// one the mailbox's cooldown held, so neither tells the owner that another
// household has just mailed the address.
func TestARefusedFirstInviteLooksLikeAHeldOne(t *testing.T) {
	t.Parallel()
	s, sender, ada := newDeliveryStack(t)
	bea := membersAPI{s.appStack, s.createHousehold(t, "bea@example.com", "en")}
	bea.invite(t, "Max", "held@example.com")
	s.mailbox.receive(t)
	live := s.open(t, ada.cookie)

	held := ada.invite(t, "Kim", "held@example.com")
	noMail(t, s.mailbox)
	sender.refuse.Store(true)
	refused := ada.invite(t, "Lee", "refused@example.com")
	s.failures(t, 1)
	// One event for each new invite, and none after.
	for range 2 {
		assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)
	}
	// A later job has been handled: the worker is done with the refused one.
	ada.invite(t, "Ola", "after@example.com")
	s.failures(t, 2)
	assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)

	listed := ada.invites(t)
	require.Len(t, listed, 3)
	for _, inv := range listed {
		assert.False(t, inv.DeliveryFailed, inv.Name)
	}
	assert.False(t, held.DeliveryFailed)
	assert.False(t, refused.DeliveryFailed)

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
	sender.next(t)
	s.clock.Advance(time.Minute)
	ada.resend(t, inv)

	sender.verdicts <- false // the older one
	sender.next(t)           // the worker is done with it
	assert.False(t, ada.failed(t, inv), "a newer send is pending")
	assert.Equal(t, 1, s.pendingLinks(t), "and keeps its link")

	sender.verdicts <- true
	require.Eventually(t, func() bool { return s.pendingLinks(t) == 0 }, 5*time.Second, 5*time.Millisecond)
	assert.False(t, ada.failed(t, inv))
}

// The mark says nothing about whether the address has an account: both are
// marked, with the same event, and both cleared, and a send the mailbox's
// cooldown holds back changes neither.
func TestTheDeliveryMarkIsTheSameWhetherOrNotTheAddressHasAnAccount(t *testing.T) {
	t.Parallel()
	s, sender, ada := newDeliveryStack(t)
	free := ada.invite(t, "Kim", "free@example.com")
	s.mailbox.receive(t)
	taken := ada.invite(t, "Lee", "taken@example.com")
	s.mailbox.receive(t)
	s.createHousehold(t, "taken@example.com", "en") // an account, after the invite
	bea := membersAPI{s.appStack, s.createHousehold(t, "bea@example.com", "en")}
	live := s.open(t, ada.cookie)

	sender.refuse.Store(true)
	s.clock.Advance(time.Minute)
	for _, id := range []uuid.UUID{free.Id, taken.Id} {
		assert.False(t, ada.resend(t, id).DeliveryFailed)
		assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)
		assert.True(t, ada.failed(t, id))
	}

	// Another household mails both addresses, then ada's sends in the same
	// minute go nowhere and leave the mark as it was.
	sender.refuse.Store(false)
	s.clock.Advance(time.Minute)
	for _, email := range []string{"free@example.com", "taken@example.com"} {
		bea.invite(t, "Max", email)
		s.mailbox.receive(t)
	}
	for _, id := range []uuid.UUID{free.Id, taken.Id} {
		assert.True(t, ada.resend(t, id).DeliveryFailed)
		assert.Equal(t, string(events.TypeInvitesChanged), live.next(t).typ)
		assert.True(t, ada.failed(t, id))
	}
	noMail(t, s.mailbox)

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
		sender.manual.Store(true)
		max := ada.invite(t, "Max", "max@example.com")
		sender.next(t) // holds the worker
		s.clock.Advance(time.Minute)
		ada.resend(t, kim)
		lee := ada.invite(t, "Lee", "lee@example.com")
		require.Equal(t, 1, s.pendingLinks(t))

		s.stopMail()
		assert.True(t, ada.failed(t, kim), "a waiting resend")
		assert.False(t, ada.failed(t, max.Id), "a first invite being sent")
		assert.False(t, ada.failed(t, lee.Id), "a waiting first invite")
		assert.Zero(t, s.pendingLinks(t))
		assert.Empty(t, sender.asked, "nothing is sent while stopping")
		noMail(t, s.mailbox)
	})
	t.Run("the account lookup fails", func(t *testing.T) {
		t.Parallel()
		s, sender, ada := newDeliveryStack(t)
		kim := sent(t, s, ada, "Kim", "kim@example.com")
		sender.manual.Store(true)
		ada.invite(t, "Max", "max@example.com")
		sender.next(t) // holds the worker
		s.clock.Advance(time.Minute)
		ada.resend(t, kim) // waits in the queue
		lee := ada.invite(t, "Lee", "lee@example.com")
		rename := func(from, to string) {
			_, err := s.superuser.Exec(t.Context(), `ALTER TABLE `+from+` RENAME TO `+to)
			require.NoError(t, err)
		}
		rename("credentials", "credentials_away")
		sender.verdicts <- true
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
