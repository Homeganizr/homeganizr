package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

// resetDuring sets verifier as member's password and forgets their devices and
// sessions, as the reset does, in a transaction of its own. While that reset
// holds its locks, uncommitted, write runs; once write waits for a lock, the
// reset commits, and write's answer is returned.
func (s appStack) resetDuring(t *testing.T, member uuid.UUID, verifier string, write func() *httptest.ResponseRecorder) *httptest.ResponseRecorder {
	t.Helper()
	return s.during(t, func(ctx context.Context) error {
		if err := postgres.NewMemberRepository().HoldExclusive(ctx, member); err != nil {
			return err
		}
		if err := postgres.NewCredentialRepository().SetPassword(ctx, member, verifier, s.clock.Now()); err != nil {
			return err
		}
		if err := postgres.NewDeviceRepository().RemoveAllBut(ctx, member, uuid.Nil, s.clock.Now()); err != nil {
			return err
		}
		_, err := postgres.NewSessionRepository().DeleteAllOf(ctx, member)
		return err
	}, write)
}

// A sign-in with the old password that is checked while a reset is under
// way makes no session: it waits for the reset, then is refused as a wrong
// password, and counted as one. The new password then signs in.
func TestASignInWithTheOldPasswordRacingAReset(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	cookie := s.createHousehold(t, "ada@example.com", "en")
	me := decodeMe(t, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(cookie)))
	verifier, err := s.passwords.Hash(t.Context(), newPassword)
	require.NoError(t, err)

	rec := s.resetDuring(t, me.Member.Id, verifier, func() *httptest.ResponseRecorder {
		return s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "X-Forwarded-For", home)
	})
	requireRefusal(t, rec, http.StatusUnauthorized, "invalid_credentials")
	assert.Nil(t, sessionCookie(rec))
	assert.Zero(t, s.rows(t, "sessions"), "no session made from the old password outlives the reset")
	assert.Empty(t, s.logs.Find("handler failed"))

	assert.Equal(t, http.StatusOK, s.signInFrom(t, stranger, "ada@example.com", newPassword))

	for range 4 {
		require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, home, "ada@example.com", testPassword))
	}
	assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, home, "ada@example.com", newPassword), "it counted as the first of five wrong tries")
}

// A member removed between the delivery worker's lookup of the address and
// the storing of the link is a member that is not there: nothing is stored,
// nothing is sent, and nothing is logged as a failure, while the next
// address gets its link.
func TestARemovalRacingTheResetEmailDeliveryIsSilent(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	owner := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	_, kim := s.inviteMember(t, owner, "Kim", "kim@example.com")

	// The removal holds the member's row until the worker, which has found
	// the address, waits for it to store the link; then it commits.
	rec := s.removeDuring(t, kim.Member.Id, func() *httptest.ResponseRecorder {
		return s.askReset(t, "kim@example.com")
	})
	requireAccepted(t, rec)

	s.askedReset(t, "ada@example.com")
	m := s.mailbox.receive(t)
	assert.Equal(t, "ada@example.com", m.To)
	s.waitForLog(t, "password reset email sent", 1)
	s.noMail(t)

	assert.Empty(t, s.logs.AtLevel("ERROR"), "a member removed under the worker is not a failure")
	assert.Empty(t, s.logs.Find("password reset delivery failed"))
	assert.Equal(t, 1, s.rows(t, "password_resets"), "only the owner's link is stored")
	assert.Zero(t, s.rows(t, "password_resets WHERE member_id = '"+kim.Member.Id.String()+"'"))
}
