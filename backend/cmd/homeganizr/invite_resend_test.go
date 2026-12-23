package main

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/mail"
)

// Sending an invite again: the link already sent keeps working until the mail
// server accepts the email that carries the new one. Only then does the new
// link replace it. What the mail server accepts is what the sender returns
// without an error.

// resendSender is the mail server of these tests: it accepts every email
// (and hands it to mailbox) unless told to refuse, and can hold an email
// until the test lets it go.
type resendSender struct {
	mailbox capturedMail
	refuse  atomic.Bool
	// hold, when set, is closed by the test to let the server answer; the
	// emails sent meanwhile are announced on held.
	hold atomic.Pointer[chan struct{}]
	held chan mail.Message
}

func newResendSender() *resendSender {
	return &resendSender{mailbox: make(capturedMail, 16), held: make(chan mail.Message, 16)}
}

func (r *resendSender) Send(ctx context.Context, m mail.Message) error {
	if gate := r.hold.Load(); gate != nil {
		r.held <- m
		select {
		case <-*gate:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	if r.refuse.Load() {
		return errors.New("550 mailbox refused")
	}
	return r.mailbox.Send(ctx, m)
}

// holdMail makes the server keep the next emails unanswered until the
// returned function is called.
func (r *resendSender) holdMail() (release func()) {
	gate := make(chan struct{})
	r.hold.Store(&gate)
	return func() {
		r.hold.Store(nil)
		close(gate)
	}
}

func (r *resendSender) heldMail(t *testing.T) mail.Message {
	t.Helper()
	select {
	case m := <-r.held:
		return m
	case <-time.After(5 * time.Second):
		t.Fatal("the email did not reach the mail server")
		return mail.Message{}
	}
}

func newResendStack(t *testing.T, opts ...stackOption) (appStack, *resendSender) {
	t.Helper()
	sender := newResendSender()
	s := newAppStackSending(t, appConfig(testHTTPConfig()), cheapHashing, sender.mailbox, sender, opts...)
	s.alignInviteClock(t)
	return s, sender
}

// linkRows is how many invites a link is stored for, as the hash of its token
// in the invite's own link: 1 while the link is the invite's link, 0 once it
// is not.
func (s appStack) linkRows(t *testing.T, token string) int {
	t.Helper()
	raw, err := base64.RawURLEncoding.DecodeString(token)
	require.NoError(t, err)
	digest := sha256.Sum256(raw)
	var n int
	require.NoError(t, s.superuser.QueryRow(t.Context(), `SELECT count(*) FROM invites WHERE token_hash = $1`, digest[:]).Scan(&n))
	return n
}

// waitUntilRetired waits for the worker to finish what it does once the mail
// server has accepted an email: the earlier link is no longer the invite's.
func (s appStack) waitUntilRetired(t *testing.T, token string) {
	t.Helper()
	require.Eventually(t, func() bool { return s.linkRows(t, token) == 0 }, 5*time.Second, 5*time.Millisecond)
}

func joinRefused(t *testing.T, s appStack, token string) {
	t.Helper()
	requireRefusal(t, s.call(t, http.MethodPost, acceptInvitePath, confirmBody(t, token, testPassword)), http.StatusGone, "invite_link_unusable")
}

// A mail server that does not accept the new email leaves the earlier link
// working, with its own end: the owner's list shows nothing changed.
func TestAFailedResendLeavesTheEarlierLinkWorking(t *testing.T) {
	t.Parallel()
	s, sender := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim@example.com")
	first := inviteToken(t, s.mailbox.receive(t))

	sender.refuse.Store(true)
	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	require.Eventually(t, func() bool { return len(s.logs.Find("invite delivery failed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	noMail(t, s.mailbox)

	assert.Equal(t, 1, s.linkRows(t, first), "the link already sent is still the invite's")
	listed := ada.invites(t)
	require.Len(t, listed, 1)
	assert.Equal(t, inv.ExpiresAt, listed[0].ExpiresAt, "the end it had")

	// It works, once; and it works after a second failure too.
	sender.refuse.Store(true)
	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	require.Eventually(t, func() bool { return len(s.logs.Find("invite delivery failed")) == 2 }, 5*time.Second, 5*time.Millisecond)
	_, me := s.join(t, first, testPassword)
	assert.Equal(t, "Kim", me.Member.Name)
}

// Until the mail server answers, the earlier link is the invite's link. Once
// it accepts the email, the new link is, and the earlier one is not.
func TestAnAcceptedResendRetiresTheEarlierLinkOnlyOnceAccepted(t *testing.T) {
	t.Parallel()
	s, sender := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim@example.com")
	first := inviteToken(t, s.mailbox.receive(t))

	release := sender.holdMail()
	s.clock.Advance(time.Minute)
	newEnd := s.clock.Now().Add(7 * 24 * time.Hour)
	again := ada.resend(t, inv.Id)
	second := inviteToken(t, sender.heldMail(t))
	assert.Equal(t, inv.ExpiresAt, again.ExpiresAt, "the answer is the invite as it stands: the earlier link, with its end")

	// The mail server has not answered: the earlier link is still the
	// invite's, with its end, in the owner's list.
	assert.Equal(t, 1, s.linkRows(t, first))
	assert.Equal(t, inv.ExpiresAt, ada.invites(t)[0].ExpiresAt)

	release()
	s.waitUntilRetired(t, first)
	require.Eventually(t, func() bool { return ada.invites(t)[0].ExpiresAt.UTC().Equal(newEnd) }, 5*time.Second, 5*time.Millisecond)
	joinRefused(t, s, first)
	_, me := s.join(t, second, testPassword)
	assert.Equal(t, "Kim", me.Member.Name)
}

// Whichever link is used first uses the invite up: the other never works
// after it, before the mail server answers or after.
func TestTwoLinksOfOneInviteAreNeverBothAccepted(t *testing.T) {
	t.Parallel()
	t.Run("the earlier link first, while the email is held", func(t *testing.T) {
		t.Parallel()
		s, sender := newResendStack(t)
		ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
		inv := ada.invite(t, "Kim", "kim@example.com")
		first := inviteToken(t, s.mailbox.receive(t))
		release := sender.holdMail()
		s.clock.Advance(time.Minute)
		ada.resend(t, inv.Id)
		second := inviteToken(t, sender.heldMail(t))

		s.join(t, first, testPassword)
		release()
		require.Eventually(t, func() bool { return len(s.logs.Find("invite email sent")) == 2 }, 5*time.Second, 5*time.Millisecond)
		joinRefused(t, s, second)
		assert.Len(t, ada.members(t), 2)
	})
	t.Run("the new link first, before the mail server answers", func(t *testing.T) {
		t.Parallel()
		s, sender := newResendStack(t)
		ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
		inv := ada.invite(t, "Kim", "kim@example.com")
		first := inviteToken(t, s.mailbox.receive(t))
		release := sender.holdMail()
		s.clock.Advance(time.Minute)
		ada.resend(t, inv.Id)
		second := inviteToken(t, sender.heldMail(t))

		s.join(t, second, testPassword)
		release()
		require.Eventually(t, func() bool { return len(s.logs.Find("invite email sent")) == 2 }, 5*time.Second, 5*time.Millisecond)
		joinRefused(t, s, first)
		assert.Len(t, ada.members(t), 2)
	})
	t.Run("the earlier link after the mail server accepted", func(t *testing.T) {
		t.Parallel()
		s, _ := newResendStack(t)
		ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
		inv := ada.invite(t, "Kim", "kim@example.com")
		first := inviteToken(t, s.mailbox.receive(t))
		s.clock.Advance(time.Minute)
		ada.resend(t, inv.Id)
		second := inviteToken(t, s.mailbox.receive(t))
		s.waitUntilRetired(t, first)

		joinRefused(t, s, first)
		s.join(t, second, testPassword)
	})
}

// A new link lasts the invite lifetime from the send; the earlier link keeps
// its own end until the new one replaces it, and does not outlive it.
func TestAResendKeepsTheEarlierLinkToItsOwnEnd(t *testing.T) {
	t.Parallel()
	s, sender := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim@example.com")
	first := inviteToken(t, s.mailbox.receive(t))

	// The earlier link runs out while the new email is refused: it stays
	// refused, and sending again later works.
	sender.refuse.Store(true)
	s.clock.Advance(7*24*time.Hour + time.Minute)
	ada.resend(t, inv.Id)
	require.Eventually(t, func() bool { return len(s.logs.Find("invite delivery failed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, inv.ExpiresAt, ada.invites(t)[0].ExpiresAt, "the old end, which has passed")
	joinRefused(t, s, first)

	sender.refuse.Store(false)
	s.clock.Advance(time.Minute)
	newEnd := s.clock.Now().Add(7 * 24 * time.Hour)
	again := ada.resend(t, inv.Id)
	assert.Equal(t, inv.ExpiresAt, again.ExpiresAt, "the answer shows the earlier end")
	second := inviteToken(t, s.mailbox.receive(t))
	s.waitUntilRetired(t, first)
	require.Eventually(t, func() bool { return ada.invites(t)[0].ExpiresAt.UTC().Equal(newEnd) }, 5*time.Second, 5*time.Millisecond, "the new end shows once the mail was accepted")
	s.join(t, second, testPassword)
}

// The mail limits count a send whether or not the mail server accepts it.
func TestAFailedResendIsStillCounted(t *testing.T) {
	t.Parallel()
	s, sender := newResendStack(t)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim@example.com")
	s.mailbox.receive(t)
	before := ada.caps(t, "kim@example.com")

	sender.refuse.Store(true)
	s.clock.Advance(time.Minute)
	ada.resend(t, inv.Id)
	require.Eventually(t, func() bool { return len(s.logs.Find("invite delivery failed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	after := ada.caps(t, "kim@example.com")
	assert.Equal(t, before.hour+1, after.hour)
	assert.Equal(t, before.day+1, after.day)
	assert.Equal(t, before.deployment+1, after.deployment)
	assert.Equal(t, 1, after.pair, "the household's minute for the mailbox started again")
	assert.Equal(t, 1, after.delivery, "and so did the deployment's")

	// The minute holds: the next try is refused, though the first failed.
	requireRefusal(t, ada.tryResend(t, inv.Id), http.StatusTooManyRequests, "too_many_requests")
}
