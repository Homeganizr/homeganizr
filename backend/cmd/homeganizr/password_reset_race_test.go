package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// resetDuring sets verifier as member's password with a link, as the reset
// does (reset_member_password), in a transaction of its own. While that reset
// holds its locks, uncommitted, write runs; once write waits for a lock, or
// has answered, the reset commits, and write's answer is returned.
func (s appStack) resetDuring(t *testing.T, household, member, verifier string, write func() *httptest.ResponseRecorder) *httptest.ResponseRecorder {
	t.Helper()
	ctx := t.Context()
	tx, err := s.superuser.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	_, err = tx.Exec(ctx, `SELECT set_config('app.household_id', $1, true)`, household)
	require.NoError(t, err)
	_, err = tx.Exec(ctx, `INSERT INTO password_resets (token_hash, member_id, household_id, expires_at)
		VALUES (sha256('racing link'::bytea), $2, $1, now() + interval '1 hour')`, household, member)
	require.NoError(t, err)
	var reset bool
	require.NoError(t, tx.QueryRow(ctx, `SELECT reset_member_password($1, $2, sha256('racing link'::bytea), $3)`,
		household, member, verifier).Scan(&reset))
	require.True(t, reset)

	answer := make(chan *httptest.ResponseRecorder, 1)
	go func() { answer <- write() }()
	var early *httptest.ResponseRecorder
	require.Eventually(t, func() bool {
		select {
		case early = <-answer:
			return true
		default:
		}
		var waiting int
		err := s.superuser.QueryRow(ctx, `SELECT count(*) FROM pg_stat_activity
			WHERE datname = current_database() AND wait_event_type = 'Lock' AND pid <> pg_backend_pid()`).Scan(&waiting)
		return err == nil && waiting > 0
	}, 5*time.Second, 5*time.Millisecond, "the write waits for the reset, or answers")
	require.NoError(t, tx.Commit(ctx))
	if early != nil {
		return early
	}
	select {
	case rec := <-answer:
		return rec
	case <-time.After(10 * time.Second):
		t.Fatal("the write did not finish after the reset")
		return nil
	}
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

	rec := s.resetDuring(t, me.Household.Id.String(), me.Member.Id.String(), verifier, func() *httptest.ResponseRecorder {
		return s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, "ada@example.com", testPassword), "X-Forwarded-For", home)
	})
	requireRefusal(t, rec, http.StatusUnauthorized, "invalid_credentials")
	assert.Nil(t, sessionCookie(rec))
	assert.Zero(t, s.rows(t, "sessions"), "no session made from the old password outlives the reset")
	assert.Empty(t, s.logs.Find("handler failed"))
	var failures int
	require.NoError(t, s.superuser.QueryRow(t.Context(), `SELECT coalesce(sum(failures), 0) FROM sign_in_throttles`).Scan(&failures))
	assert.Positive(t, failures, "counted as a wrong try")

	assert.Equal(t, http.StatusOK, s.signInFrom(t, home, "ada@example.com", newPassword))
}

// A member removed between the delivery worker's lookup of the address and
// the storing of the link is a member that is not there: nothing is stored,
// nothing is sent, and nothing is logged as a failure. The worker takes its
// jobs one at a time, so once the next address's email is sent, the removed
// member's job is over.
func TestARemovalRacingTheResetEmailDeliveryIsSilent(t *testing.T) {
	t.Parallel()
	s := newInviteAppStack(t, appConfig(testHTTPConfig()))
	owner := membersAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	_, kim := s.inviteMember(t, owner, "Kim", "kim@example.com")

	// The removal holds the member's row until the worker, which has found
	// the address, waits for it to store the link; then it commits.
	rec := s.removeDuring(t, kim.Household.Id.String(), kim.Member.Id.String(), func() *httptest.ResponseRecorder {
		return s.askReset(t, "kim@example.com")
	})
	acceptedSignup(t, rec)

	s.askedReset(t, "ada@example.com")
	m := s.mailbox.receive(t)
	assert.Equal(t, "ada@example.com", m.To)
	s.waitForLog(t, "password reset email sent", 1)
	noMail(t, s.mailbox)

	assert.Empty(t, s.logs.AtLevel("ERROR"), "a member removed under the worker is not a failure")
	assert.Empty(t, s.logs.Find("password reset delivery failed"))
	assert.Equal(t, 1, s.rows(t, "password_resets"), "only the owner's link is stored")
	assert.Zero(t, s.rows(t, "password_resets WHERE member_id = '"+kim.Member.Id.String()+"'"))
}
