package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

// The limits on invite mail: the household's day and hour, and a minute for one
// mailbox, whatever tag follows a plus sign.

func (a membersAPI) tryInvite(t *testing.T, email string) *httptest.ResponseRecorder {
	t.Helper()
	return a.do(t, http.MethodPost, "/api/v1/invites", inviteBody(t, "Guest", email))
}

func (a membersAPI) tryResend(t *testing.T, id uuid.UUID) *httptest.ResponseRecorder {
	t.Helper()
	return a.do(t, http.MethodPost, "/api/v1/invites/"+id.String()+"/resend", "")
}

// requireSameAnswer fails unless two refusals are the same to the byte, the
// wait included.
func requireSameAnswer(t *testing.T, a, b *httptest.ResponseRecorder) {
	t.Helper()
	assert.Equal(t, a.Code, b.Code)
	assert.JSONEq(t, a.Body.String(), b.Body.String())
	assert.Equal(t, a.Header().Get("Retry-After"), b.Header().Get("Retry-After"))
	assert.NotEmpty(t, a.Header().Get("Retry-After"))
}

func capsConfig(daily int) config.Config {
	cfg := appConfig(testHTTPConfig())
	cfg.Invites.HouseholdMailLimit = 1000
	cfg.Invites.HouseholdDailyMailLimit = daily
	return cfg
}

// A household sends 30 messages in 24 hours from its first, for a new invite
// and for sending again alike; a message that is
// refused does not count, and a new day starts from the next message.
func TestAHouseholdsInviteMailIsLimitedToADay(t *testing.T) {
	t.Parallel()
	s := newInviteAppStack(t, capsConfig(3))
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	first := ada.invite(t, "Kim", "kim@example.com")
	s.mailbox.receive(t)
	for _, e := range []string{"lou@example.com", "max@example.com"} {
		s.clock.Advance(2 * time.Minute)
		ada.invite(t, "Guest", e)
		s.mailbox.receive(t)
	}
	s.clock.Advance(2 * time.Minute)

	// The fourth message is refused, as a new invite and as sending again.
	rec := ada.tryInvite(t, "nan@example.com")
	e := requireRefusal(t, rec, http.StatusTooManyRequests, "invite_daily_limit")
	assert.Equal(t, "No more invites can be sent from this household today. Try again tomorrow.", e.Message)
	assert.NotEmpty(t, rec.Header().Get("Retry-After"))
	requireRefusal(t, ada.tryResend(t, first.Id), http.StatusTooManyRequests, "invite_daily_limit")
	s.noMail(t)
	assert.Len(t, ada.invites(t), 3, "nothing was stored")

	// The limit still holds two hours on.
	s.clock.Advance(2 * time.Hour)
	requireRefusal(t, ada.tryInvite(t, "nan@example.com"), http.StatusTooManyRequests, "invite_daily_limit")
	requireRefusal(t, ada.tryResend(t, first.Id), http.StatusTooManyRequests, "invite_daily_limit")

	// Once the day is over, the next day has its own three messages.
	s.clock.Advance(23 * time.Hour)
	for range 3 {
		s.clock.Advance(2 * time.Minute)
		ada.resend(t, first.Id)
		s.mailbox.receive(t)
	}
	s.clock.Advance(2 * time.Minute)
	requireRefusal(t, ada.tryResend(t, first.Id), http.StatusTooManyRequests, "invite_daily_limit")
}

// A request that a later refusal ends gives every count back: the mailbox's
// minute, the household's hour and its day.
func TestARefusedInviteGivesTheCountsBack(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		name        string
		hour, day   int
		refusedCode string
	}{
		{"the hour", 2, 1000, "too_many_requests"},
		{"the day", 1000, 2, "invite_daily_limit"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			cfg := capsConfig(tc.day)
			cfg.Invites.HouseholdMailLimit = tc.hour
			s := newInviteAppStack(t, cfg)
			ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
			ada.invite(t, "Kim", "kim@example.com")
			s.mailbox.receive(t)
			s.clock.Advance(2 * time.Minute)

			for range 3 {
				requireRefusal(t, ada.tryInvite(t, "kim@example.com"), http.StatusConflict, "already_invited")
			}
			ada.invite(t, "Lou", "lou@example.com")
			s.mailbox.receive(t)
			requireRefusal(t, ada.tryInvite(t, "max@example.com"), http.StatusTooManyRequests, tc.refusedCode)
			s.noMail(t)
		})
	}
}

// Spellings of one mailbox that differ by a plus tag share its minute; the
// invite keeps the address in its stored form, plus tag included.
func TestPlusTaggedSpellingsShareTheMailboxMinute(t *testing.T) {
	t.Parallel()
	s := newInviteAppStack(t, appConfig(testHTTPConfig()))
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	inv := ada.invite(t, "Kim", "kim+1@example.com")
	assert.Equal(t, "kim+1@example.com", inv.Email, "the stored form, plus tag included")
	assert.Equal(t, "kim+1@example.com", s.mailbox.receive(t).To)

	requireRefusal(t, ada.tryInvite(t, "kim+2@example.com"), http.StatusTooManyRequests, "too_many_requests")
	assert.Len(t, ada.invites(t), 1)
	s.noMail(t)

	// A different mailbox is its own.
	ada.invite(t, "Lou", "lou+1@example.com")
	s.mailbox.receive(t)
}

// The answer to a refusal is the same whether or not the address has an
// account.
func TestInviteMailRefusalsAreTheSameWithOrWithoutAnAccount(t *testing.T) {
	t.Parallel()
	s := newInviteAppStack(t, capsConfig(3))
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	s.inviteMember(t, ada, "Bea", "bea@example.com") // an address with an account
	s.clock.Advance(2 * time.Minute)
	withAccount := ada.invite(t, "Has", "bea@example.com")
	s.mailbox.receive(t) // the message that says the address has an account
	without := ada.invite(t, "None", "nobody@example.com")
	s.mailbox.receive(t)
	s.clock.Advance(2 * time.Minute)

	a, b := ada.tryResend(t, withAccount.Id), ada.tryResend(t, without.Id)
	requireRefusal(t, a, http.StatusTooManyRequests, "invite_daily_limit")
	requireSameAnswer(t, a, b)
	ada.withdraw(t, withAccount.Id)
	ada.withdraw(t, without.Id)
	a, b = ada.tryInvite(t, "bea@example.com"), ada.tryInvite(t, "nobody@example.com")
	requireRefusal(t, a, http.StatusTooManyRequests, "invite_daily_limit")
	requireSameAnswer(t, a, b)
	s.noMail(t)
}
