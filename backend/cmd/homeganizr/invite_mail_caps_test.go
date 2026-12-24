package main

import (
	"crypto/sha256"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

// The limits on invite mail: the household's day and hour, and a minute for one
// mailbox, whatever tag follows a plus sign.

// mailCaps is the count of each counter of one invite message, or -1 when
// the counter has no row.
type mailCaps struct{ mailbox, hour, day int }

func (s appStack) counterHits(t *testing.T, limit, value string) int {
	t.Helper()
	key := sha256.Sum256([]byte("homeganizr rate limit\x00" + limit + "\x00" + value))
	var hits int
	err := s.superuser.QueryRow(t.Context(), `SELECT hits FROM rate_limits WHERE key = $1`, key[:]).Scan(&hits)
	if err != nil {
		return -1
	}
	return hits
}

func (a membersAPI) caps(t *testing.T, mailbox string) mailCaps {
	t.Helper()
	h := a.s.householdID(t).String()
	return mailCaps{
		mailbox: a.s.counterHits(t, "invite_household_recipient", h+"\x00"+mailbox),
		hour:    a.s.counterHits(t, "invite_household", h),
		day:     a.s.counterHits(t, "invite_household_daily", h),
	}
}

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
// and for sending again alike; the count survives a sweep after two hours and
// the counter is deleted once its window is over.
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
	before := ada.caps(t, "nan@example.com")
	require.Equal(t, 3, before.day)

	// The fourth message is refused, as a new invite and as sending again.
	rec := ada.tryInvite(t, "nan@example.com")
	e := requireRefusal(t, rec, http.StatusTooManyRequests, "invite_daily_limit")
	assert.Equal(t, "No more invites can be sent from this household today. Try again tomorrow.", e.Message)
	assert.NotEmpty(t, rec.Header().Get("Retry-After"))
	requireRefusal(t, ada.tryResend(t, first.Id), http.StatusTooManyRequests, "invite_daily_limit")
	s.noMail(t)
	assert.Len(t, ada.invites(t), 3, "nothing was stored")
	assert.Equal(t, before, ada.caps(t, "nan@example.com"), "nothing stays counted")
	assert.Equal(t, 3, ada.caps(t, "kim@example.com").day)

	// A sweep two hours on deletes the hour's and minute's counters, not the
	// day's, and the limit still holds.
	s.clock.Advance(2 * time.Hour)
	_, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Equal(t, 1, s.namespaceRows(t, "invites"), "only the household's day is left")
	assert.Equal(t, 3, ada.caps(t, "nan@example.com").day)
	requireRefusal(t, ada.tryInvite(t, "nan@example.com"), http.StatusTooManyRequests, "invite_daily_limit")
	requireRefusal(t, ada.tryResend(t, first.Id), http.StatusTooManyRequests, "invite_daily_limit")

	// Once the day is over and a sweep has run, nothing is left, and mail
	// goes out again.
	s.clock.Advance(23 * time.Hour)
	_, err = s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Zero(t, s.namespaceRows(t, "invites"))
	ada.invite(t, "Nan", "nan@example.com")
	s.mailbox.receive(t)
	assert.Equal(t, 1, ada.caps(t, "nan@example.com").day, "a new day starts")
}

// A request that a later refusal ends gives every count back, the day's
// included.
func TestARefusedInviteGivesTheCountsBack(t *testing.T) {
	t.Parallel()
	s := newInviteAppStack(t, capsConfig(10))
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	ada.invite(t, "Kim", "kim@example.com")
	s.mailbox.receive(t)
	s.clock.Advance(2 * time.Minute)
	before := ada.caps(t, "kim@example.com")
	require.Equal(t, 1, before.day)

	requireRefusal(t, ada.tryInvite(t, "kim@example.com"), http.StatusConflict, "already_invited")
	assert.Equal(t, before, ada.caps(t, "kim@example.com"))
	s.noMail(t)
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

// The household's day and hour are not evicted at the ceiling while their
// window runs, though everything that is over is.
func TestTheHouseholdsCountersAreNotEvictedWhileTheirWindowRuns(t *testing.T) {
	t.Parallel()
	cfg := capsConfig(10)
	cfg.Counters.MaxRows = 12
	s := newInviteAppStack(t, cfg)
	ada := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	ada.invite(t, "Kim", "kim@example.com")
	s.mailbox.receive(t)
	s.clock.Advance(30 * time.Minute)
	// Counters that are long over fill the flow to its ceiling.
	_, err := s.superuser.Exec(t.Context(), `INSERT INTO rate_limits (key, namespace, window_start, hits, ends_at)
		SELECT sha256(convert_to('over ' || i, 'UTF8')), 'invites', $1, 1, $1 FROM generate_series(1, 2) i`,
		s.clock.Now().Add(-time.Hour))
	require.NoError(t, err)
	// And live counters, unprotected, whose windows started after the day's
	// and the hour's: the second step of the eviction takes the oldest first,
	// so an unprotected day counter would go before them.
	_, err = s.superuser.Exec(t.Context(), `INSERT INTO rate_limits (key, namespace, window_start, hits, ends_at)
		SELECT sha256(convert_to('live ' || i, 'UTF8')), 'invites', $1, 1, $2 FROM generate_series(1, 20) i`,
		s.clock.Now().Add(-10*time.Minute), s.clock.Now().Add(time.Hour))
	require.NoError(t, err)
	s.clock.Advance(11 * time.Second) // the ceiling counts again

	ada.invite(t, "Lou", "lou@example.com")
	s.mailbox.receive(t)
	var live int
	require.NoError(t, s.superuser.QueryRow(t.Context(), `SELECT count(*) FROM rate_limits WHERE namespace = 'invites' AND NOT protected AND key IN (SELECT sha256(convert_to('live ' || i, 'UTF8')) FROM generate_series(1, 20) i)`).Scan(&live))
	assert.Less(t, live, 20, "the second step of the eviction ran")
	assert.Equal(t, 2, ada.caps(t, "lou@example.com").day, "the day's counter survived and counted on")
	assert.Equal(t, 2, ada.caps(t, "lou@example.com").hour)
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
