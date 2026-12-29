package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

// What a member changes of their own account on Me: their name and colour,
// their password and their email (docs/product.md, "Me").

const (
	profilePath      = "/api/v1/me/profile"
	myPasswordPath   = "/api/v1/me/password"
	emailChangePath  = "/api/v1/me/email-change"
	confirmEmailPath = "/api/v1/email-confirmations"
)

func jsonBody(t *testing.T, fields map[string]string) string {
	t.Helper()
	b, err := json.Marshal(fields)
	require.NoError(t, err)
	return string(b)
}

func (s appStack) changeProfile(t *testing.T, b *browser, body string) *httptest.ResponseRecorder {
	t.Helper()
	return s.asBrowser(t, b, http.MethodPatch, profilePath, body)
}

// changePassword changes it as the browser, which keeps what the answer sets.
func (s appStack) changePassword(t *testing.T, b *browser, password, next string) *httptest.ResponseRecorder {
	t.Helper()
	rec := s.asBrowser(t, b, http.MethodPut, myPasswordPath, jsonBody(t, map[string]string{"password": password, "new_password": next}))
	b.learn(rec)
	return rec
}

func (s appStack) requestEmail(t *testing.T, b *browser, password, email string) *httptest.ResponseRecorder {
	t.Helper()
	return s.asBrowser(t, b, http.MethodPost, emailChangePath, jsonBody(t, map[string]string{"password": password, "email": email}))
}

// askedEmail asks for a change of email that must be taken, and returns the
// link's token: the note to the current address comes first.
func (s appStack) askedEmail(t *testing.T, b *browser, current, email string) string {
	t.Helper()
	rec := s.requestEmail(t, b, testPassword, email)
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	note := s.mailbox.receive(t)
	require.Equal(t, current, note.To)
	link := s.mailbox.receive(t)
	require.Equal(t, email, link.To)
	return confirmToken(t, link)
}

func confirmToken(t *testing.T, m mail.Message) string {
	t.Helper()
	token, ok := strings.CutPrefix(m.Link, "https://web.example.test/confirm-email#token=")
	require.True(t, ok, "the link is the confirmation screen of the public origin: %q", m.Link)
	require.Len(t, token, 43)
	return token
}

func (s appStack) confirmEmail(t *testing.T, token string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	return s.confirmEmailWith(t, token, testPassword, headers...)
}

func (s appStack) confirmEmailWith(t *testing.T, token, password string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	return s.call(t, http.MethodPost, confirmEmailPath, jsonBody(t, map[string]string{"token": token, "password": password}), headers...)
}

func (s appStack) waitingEmail(t *testing.T, b *browser) *gen.EmailChange {
	t.Helper()
	rec := s.asBrowser(t, b, http.MethodGet, emailChangePath, "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var state gen.EmailChangeState
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &state))
	return state.Waiting
}

func (s appStack) emailOf(t *testing.T, member uuid.UUID) string {
	t.Helper()
	var email string
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT email FROM credentials WHERE member_id = $1`, member).Scan(&email))
	return email
}

func (s appStack) signedIn(t *testing.T, b *browser) bool {
	t.Helper()
	return s.asBrowser(t, b, http.MethodGet, "/api/v1/me", "").Code == http.StatusOK
}

func TestAMemberChangesTheirNameAndColourAndOthersSeeIt(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	before := getMe(t, s.appStack, kim.session())
	adaLive, kimLive := s.open(t, ada.session()), s.open(t, kim.session())

	rec := s.changeProfile(t, kim, `{"name":"  Kim   Lee ","colour":"sky"}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	me := decodeMe(t, rec)
	assert.Equal(t, before.Member.Id, me.Member.Id)
	assert.Greater(t, me.Version, before.Version)
	assert.Equal(t, me, getMe(t, s.appStack, kim.session()), "the answer is what a read returns")

	seen := []string{kimLive.next(t).typ, kimLive.next(t).typ}
	assert.ElementsMatch(t, []string{"me.updated", "members.changed"}, seen)
	assert.Equal(t, "members.changed", adaLive.next(t).typ, "another member's screen hears of it")

	members := membersAPI{s.appStack, ada.session()}.members(t)
	var names []string
	for _, m := range members {
		names = append(names, m.Name)
	}
	assert.Contains(t, names, me.Member.Name)
	assert.Contains(t, names, "Ada", "nobody else's name changed")
}

func TestAProfileChangeIsChecked(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	adas := getMe(t, s, ada.session()).Member.Colour

	requireRefusal(t, s.changeProfile(t, kim, fmt.Sprintf(`{"name":"Someone","colour":%q}`, adas)), http.StatusConflict, "colour_taken")
	assert.Equal(t, "Kim", getMe(t, s, kim.session()).Member.Name, "a refusal changes neither")
	assert.Equal(t, http.StatusOK, s.changeProfile(t, ada, fmt.Sprintf(`{"colour":%q}`, adas)).Code, "their own colour again")

	requireRefusal(t, s.changeProfile(t, kim, `{"name":"   "}`), http.StatusUnprocessableEntity, "invalid_name")
	requireRefusal(t, s.changeProfile(t, kim, fmt.Sprintf(`{"name":%q}`, strings.Repeat("a", 81))), http.StatusUnprocessableEntity, "invalid_name")
	for _, body := range []string{`{}`, `{"name":""}`, `{"colour":"not a colour"}`} {
		requireRefusal(t, s.changeProfile(t, kim, body), http.StatusBadRequest, "invalid_request")
	}
	require.Equal(t, http.StatusOK, s.changeProfile(t, kim, fmt.Sprintf(`{"name":%q}`, strings.Repeat("é", 80))).Code)
	assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodPatch, profilePath, `{"name":"X"}`).Code)
}

// Two members who take the same free colour at once: one has it.
func TestTwoMembersTakingOneColour(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	taken := map[gen.MemberColour]bool{getMe(t, s, ada.session()).Member.Colour: true, getMe(t, s, kim.session()).Member.Colour: true}
	var free gen.MemberColour
	for _, c := range service.MemberColours {
		if !taken[gen.MemberColour(c)] {
			free = gen.MemberColour(c)
			break
		}
	}
	require.NotEmpty(t, free)
	codes := make([]int, 2)
	var wg sync.WaitGroup
	for i, b := range []*browser{ada, kim} {
		wg.Go(func() { codes[i] = s.changeProfile(t, b, fmt.Sprintf(`{"colour":%q}`, free)).Code })
	}
	wg.Wait()
	assert.ElementsMatch(t, []int{http.StatusOK, http.StatusConflict}, codes)
}

func TestProfileChangesAreLimited(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	for range 10 {
		require.Equal(t, http.StatusOK, s.changeProfile(t, ada, `{"name":"Ada"}`).Code)
	}
	rec := s.changeProfile(t, ada, `{"name":"Ada"}`)
	assert.Equal(t, http.StatusTooManyRequests, rec.Code, rec.Body.String())
	assert.NotEmpty(t, rec.Header().Get("Retry-After"))
}

// An agent changes the name of the member it acts for, under the read or
// write rule, and has no tool for the password or the email.
func TestAnAgentChangesTheNameButNeverThePasswordOrTheEmail(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	api := agentsAPI{s, ada.session()}
	base := s.served(t)
	writer := agent(t, base, api.create(t, `{"name":"Writer","access":"read_write"}`).Secret)
	reader := agent(t, base, api.create(t, `{"name":"Reader","access":"read"}`).Secret)

	assert.Contains(t, listTools(t, writer), "update_my_profile")
	assert.NotContains(t, listTools(t, reader), "update_my_profile")
	failed, _ := useTool(t, writer, "update_my_profile", map[string]any{"body": map[string]any{"name": "Ada L"}})
	assert.False(t, failed)
	assert.Equal(t, "Ada L", getMe(t, s, ada.session()).Member.Name)

	for _, tool := range toolcatalog.All() {
		low := strings.ToLower(tool.Name)
		assert.NotContains(t, low, "password")
		assert.NotContains(t, low, "email")
	}
}

// A new password ends every other session, forgets the other devices and ends
// the links; this browser stays, with a new session.
func TestChangingThePassword(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	laptop := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, laptop, "Kim", "kim@example.com")
	phone := newBrowser()
	require.Equal(t, http.StatusOK, s.signInAs(t, phone, "198.51.100.20", "ada@example.com", testPassword).Code)
	secret := agentsAPI{s.appStack, laptop.session()}.create(t, `{"name":"Bot","access":"read"}`).Secret
	s.askedReset(t, "ada@example.com")
	resetLink := resetToken(t, s.mailbox.receive(t))
	confirmLink := s.askedEmail(t, laptop, "ada@example.com", "new@example.com")
	phoneLive := s.open(t, phone.session())
	stolen := laptop.copyOf()

	rec := s.changePassword(t, laptop, testPassword, newPassword)
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assert.NotEqual(t, stolen.session().Value, laptop.session().Value)
	assert.True(t, s.signedIn(t, laptop), "this browser stays signed in")
	assert.False(t, s.signedIn(t, phone))
	assert.False(t, s.signedIn(t, stolen), "a copy of the earlier session stops working")
	assert.True(t, s.signedIn(t, kim), "another member keeps theirs")
	assert.Equal(t, "session.ended", phoneLive.next(t).typ)
	assert.Len(t, s.sessionsOf(t, "ada@example.com"), 1)
	assert.Len(t, s.listDevices(t, laptop), 1)
	assert.Equal(t, http.StatusOK, s.rawMCP(t, "Authorization", "Bearer "+secret).Code, "access tokens stay")

	m := s.mailbox.receive(t)
	assert.Equal(t, "ada@example.com", m.To)
	assert.Empty(t, m.Link, "no link that signs in")
	assert.NotContains(t, m.Text, "http")

	assert.Zero(t, s.rows(t, "email_changes"))
	requireRefusal(t, s.resetPassword(t, resetLink, "another long password"), http.StatusGone, "password_reset_link_unusable")
	requireRefusal(t, s.confirmEmail(t, confirmLink), http.StatusGone, "email_change_link_unusable")

	requireRefusal(t, s.signInAs(t, newBrowser(), home, "ada@example.com", testPassword), http.StatusUnauthorized, "invalid_credentials")
	assert.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, "ada@example.com", newPassword).Code)

	text := s.logs.Text()
	for _, private := range []string{testPassword, newPassword, "ada@example.com", "new@example.com", confirmLink, laptop.session().Value} {
		assert.NotContains(t, text, private)
	}
}

// Wrong tries at the current password are the device's own count, the one its
// sign-in and the other questions for the password use.
func TestWrongCurrentPasswordsShareTheDevicesCount(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	requireRefusal(t, s.changePassword(t, ada, "not the password", "short"), http.StatusUnprocessableEntity, "password_too_short")
	assert.Zero(t, s.failuresOfTheMarkedDevice(t), "a new password that is too short tries nothing")

	requireRefusal(t, s.changePassword(t, ada, "not the password", newPassword), http.StatusUnprocessableEntity, "wrong_password")
	requireRefusal(t, s.requestEmail(t, ada, "not the password", "new@example.com"), http.StatusUnprocessableEntity, "wrong_password")
	requireRefusal(t, s.createToken(t, ada, "not the password"), http.StatusUnprocessableEntity, "wrong_password")
	assert.Equal(t, 3, s.failuresOfTheMarkedDevice(t), "one count for the three")
	requireRefusal(t, s.changePassword(t, ada, "not the password", newPassword), http.StatusUnprocessableEntity, "wrong_password")
	s.requestEmail(t, ada, "not the password", "new@example.com")

	for _, rec := range []*httptest.ResponseRecorder{
		s.changePassword(t, ada, testPassword, newPassword),
		s.requestEmail(t, ada, testPassword, "new@example.com"),
	} {
		requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_attempts")
		assert.NotEmpty(t, rec.Header().Get("Retry-After"))
	}
	s.noMail(t)
	assert.True(t, s.signedIn(t, ada))
	s.clock.Advance(time.Minute)
	assert.Equal(t, http.StatusNoContent, s.changePassword(t, ada, testPassword, newPassword).Code)
}

func TestPasswordChangesAreLimited(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	now, next := testPassword, newPassword
	for range 10 {
		rec := s.changePassword(t, ada, now, next)
		require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
		s.mailbox.receive(t)
		now, next = next, now
	}
	rec := s.changePassword(t, ada, now, next)
	assert.Equal(t, http.StatusTooManyRequests, rec.Code, rec.Body.String())
	assert.True(t, s.signedIn(t, ada))
	s.clock.Advance(time.Hour)
	assert.Equal(t, http.StatusNoContent, s.changePassword(t, ada, now, next).Code)
}

// Two changes at once from the same password: one goes through.
func TestTwoPasswordChangesAtOnce(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	laptop := s.newMember(t, "ada@example.com")
	phone := newBrowser()
	require.Equal(t, http.StatusOK, s.signInAs(t, phone, home, "ada@example.com", testPassword).Code)
	browsers := []*browser{laptop, phone}
	passwords := []string{"the laptop's password", "the phone's password"}
	codes := make([]int, 2)
	var wg sync.WaitGroup
	for i, b := range browsers {
		wg.Go(func() { codes[i] = s.changePassword(t, b, testPassword, passwords[i]).Code })
	}
	wg.Wait()
	won := 0
	if codes[1] == http.StatusNoContent {
		won = 1
	}
	require.Equal(t, http.StatusNoContent, codes[won], "%v", codes)
	require.NotEqual(t, http.StatusNoContent, codes[1-won], "%v", codes)
	assert.Less(t, codes[1-won], 500)
	assert.True(t, s.signedIn(t, browsers[won]))
	assert.False(t, s.signedIn(t, browsers[1-won]))
	assert.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), stranger, "ada@example.com", passwords[won]).Code)
	assert.Len(t, s.sessionsOf(t, "ada@example.com"), 2)
}

// A change of password whose current password was checked while a reset is
// under way waits for the reset, then changes nothing.
func TestAPasswordChangeRacingAReset(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	me := getMe(t, s, ada.session())
	verifier, err := s.passwords.Hash(t.Context(), "set by the reset link")
	require.NoError(t, err)
	rec := s.resetDuring(t, me.Member.Id, verifier, func() *httptest.ResponseRecorder {
		return s.changePassword(t, ada.copyOf(), testPassword, newPassword)
	})
	assert.GreaterOrEqual(t, rec.Code, 400)
	assert.Less(t, rec.Code, 500, rec.Body.String())
	assert.Nil(t, sessionCookie(rec))
	assert.Zero(t, s.rows(t, "sessions"))
	s.noMail(t)
	assert.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, "ada@example.com", "set by the reset link").Code)
}

func TestChangingTheEmail(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.newMember(t, "ada@example.com")
	member := getMe(t, s.appStack, ada.session()).Member.Id
	assert.Nil(t, s.waitingEmail(t, ada))
	s.askedReset(t, "ada@example.com")
	resetLink := resetToken(t, s.mailbox.receive(t))
	live := s.open(t, ada.session())

	rec := s.requestEmail(t, ada, testPassword, "  NEW@example.com ")
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	assert.Equal(t, "email_change.changed", live.next(t).typ)
	note, link := s.mailbox.receive(t), s.mailbox.receive(t)
	assert.Equal(t, "ada@example.com", note.To)
	assert.Empty(t, note.Link)
	assert.NotContains(t, strings.ToLower(note.Text), "new@example.com", "the note does not name the new address")
	assert.Equal(t, "new@example.com", link.To)
	assert.NotContains(t, link.Text, "Ada")
	token := confirmToken(t, link)
	var stored []byte
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT token_hash FROM email_changes`).Scan(&stored))
	assert.Equal(t, tokenHash(t, token), stored, "only the hash is stored")

	waiting := s.waitingEmail(t, ada)
	require.NotNil(t, waiting)
	assert.Equal(t, "new@example.com", string(waiting.Email))
	assert.True(t, waiting.ExpiresAt.Equal(s.clock.Now().Add(time.Hour)), "as long as a reset link")
	assert.Equal(t, "ada@example.com", s.emailOf(t, member), "nothing changes before the link is opened")

	requireRefusal(t, s.confirmEmail(t, token, "Sec-Fetch-Site", "cross-site"), http.StatusForbidden, "cross_origin")
	sessions := s.rows(t, "sessions")
	rec = s.confirmEmail(t, token)
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assert.Empty(t, rec.Header().Values("Set-Cookie"), "nobody is signed in")
	assert.Equal(t, sessions, s.rows(t, "sessions"))
	assert.Equal(t, "new@example.com", s.emailOf(t, member))
	assert.True(t, s.signedIn(t, ada), "sessions stay")
	assert.ElementsMatch(t, []string{"me.updated", "email_change.changed"}, []string{live.next(t).typ, live.next(t).typ})
	assert.Nil(t, s.waitingEmail(t, ada))

	told := s.mailbox.receive(t)
	assert.Equal(t, "ada@example.com", told.To)
	assert.Empty(t, told.Link)
	assert.NotContains(t, told.Text, "new@example.com")
	requireRefusal(t, s.resetPassword(t, resetLink, newPassword), http.StatusGone, "password_reset_link_unusable")
	requireRefusal(t, s.confirmEmail(t, token), http.StatusGone, "email_change_link_unusable")

	requireRefusal(t, s.signInAs(t, newBrowser(), home, "ada@example.com", testPassword), http.StatusUnauthorized, "invalid_credentials")
	assert.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, "new@example.com", testPassword).Code)
	text := s.logs.Text()
	for _, private := range []string{token, "ada@example.com", "new@example.com"} {
		assert.NotContains(t, text, private)
	}
}

func TestAnEmailChangeIsReplacedCancelledAndRunsOut(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	first := s.askedEmail(t, ada, "ada@example.com", "one@example.com")
	second := s.askedEmail(t, ada, "ada@example.com", "two@example.com")
	requireRefusal(t, s.confirmEmail(t, first), http.StatusGone, "email_change_link_unusable")
	assert.Equal(t, "two@example.com", string(s.waitingEmail(t, ada).Email))

	for range 2 { // pressing again is no failure
		require.Equal(t, http.StatusNoContent, s.asBrowser(t, ada, http.MethodDelete, emailChangePath, "").Code)
	}
	assert.Nil(t, s.waitingEmail(t, ada))
	requireRefusal(t, s.confirmEmail(t, second), http.StatusGone, "email_change_link_unusable")

	third := s.askedEmail(t, ada, "ada@example.com", "three@example.com")
	s.clock.Advance(time.Hour)
	assert.Nil(t, s.waitingEmail(t, ada))
	requireRefusal(t, s.confirmEmail(t, third), http.StatusGone, "email_change_link_unusable")
	for _, bad := range []string{strings.Repeat("A", 43), "no"} {
		assert.Contains(t, []int{http.StatusGone, http.StatusBadRequest}, s.confirmEmail(t, bad).Code)
	}
}

// The answer to asking, and what the member can read after, are the same for a
// free address, a member's and an invited one; only the free one gets a link.
func TestAskingForAnEmailChangeSaysNothingOfWhoIsAMember(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	membersAPI{s, ada.session()}.invite(t, "Lee", "lee@example.com")
	s.mailbox.receive(t)

	shape := func(rec *httptest.ResponseRecorder, email string) string {
		h := rec.Header().Clone()
		h.Del("Date")
		h.Del("X-Request-Id")
		h.Del("Content-Length")
		return fmt.Sprint(rec.Code, h, strings.ReplaceAll(rec.Body.String(), email, "EMAIL"))
	}
	var answers []string
	for _, email := range []string{"free@example.com", "ada@example.com", "lee@example.com"} {
		rec := s.requestEmail(t, kim, testPassword, email)
		answers = append(answers, shape(rec, email))
		waiting := s.waitingEmail(t, kim)
		require.NotNil(t, waiting)
		assert.Equal(t, email, string(waiting.Email))
		assert.Equal(t, "kim@example.com", s.mailbox.receive(t).To, "the note to the current address")
		if email == "free@example.com" {
			assert.Equal(t, email, s.mailbox.receive(t).To)
		}
		s.noMail(t)
		lines := s.logs.Find("account emails handled")
		assert.Len(t, lines, len(answers), "one line for each request, whatever the address")
	}
	assert.Equal(t, answers[0], answers[1])
	assert.Equal(t, answers[0], answers[2])
	assert.Empty(t, s.logs.AtLevel("ERROR"))

	requireRefusal(t, s.requestEmail(t, kim, testPassword, "KIM@example.com"), http.StatusUnprocessableEntity, "email_unchanged")
	requireRefusal(t, s.requestEmail(t, kim, testPassword, "not an email"), http.StatusUnprocessableEntity, "invalid_email")
}

func TestEmailChangesAreLimited(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	n := 0
	ask := func() int { n++; return s.requestEmail(t, ada, testPassword, fmt.Sprintf("n%d@example.com", n)).Code }
	receive := func() { s.mailbox.receive(t); s.mailbox.receive(t) }
	for range 4 {
		for range 5 {
			require.Equal(t, http.StatusAccepted, ask())
			receive()
		}
		require.Equal(t, http.StatusTooManyRequests, ask(), "five an hour")
		s.clock.Advance(time.Hour)
	}
	assert.Equal(t, http.StatusTooManyRequests, ask(), "twenty a day")
	s.noMail(t)
	s.clock.Advance(24 * time.Hour)
	assert.Equal(t, http.StatusAccepted, ask())
}

// One mailbox gets one link a minute whoever asks, and the household as a whole
// can send so many an hour. A refused request leaves the earlier link alone.
func TestEmailChangeLinksAreLimitedPerMailboxAndHousehold(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	members := []*browser{ada}
	for _, name := range []string{"kim", "lee", "noor"} {
		members = append(members, s.invitedMember(t, ada, name, name+"@example.com"))
	}
	kim := members[1]
	link := s.askedEmail(t, kim, "kim@example.com", "outsider@example.org")
	for _, email := range []string{"outsider@example.org", "Outsider+2@example.org"} {
		requireRefusal(t, s.requestEmail(t, ada, testPassword, email), http.StatusTooManyRequests, "too_many_requests")
	}
	requireRefusal(t, s.requestEmail(t, kim, testPassword, "outsider+3@example.org"), http.StatusTooManyRequests, "too_many_requests")
	s.noMail(t)
	require.Equal(t, http.StatusNoContent, s.confirmEmail(t, link).Code, "the earlier link still works")
	s.mailbox.receive(t)

	sent := 1
	for i, b := range members {
		for n := range 5 {
			if b == kim && n == 4 {
				break // the fifth of Kim's is the one above
			}
			require.Equal(t, http.StatusAccepted, s.requestEmail(t, b, testPassword, fmt.Sprintf("m%d-%d@example.org", i, n)).Code)
			sent++
			s.mailbox.receive(t)
			s.mailbox.receive(t)
		}
	}
	require.Equal(t, 20, sent)
	fifth := s.invitedMember(t, ada, "Vera", "vera@example.com")
	requireRefusal(t, s.requestEmail(t, fifth, testPassword, "vera2@example.org"), http.StatusTooManyRequests, "too_many_requests")
	s.clock.Advance(time.Hour)
	assert.Equal(t, http.StatusAccepted, s.requestEmail(t, fifth, testPassword, "vera2@example.org").Code)
}

// Whoever holds the link alone, such as a stranger whose mailbox a mistyped
// address belongs to, changes nothing. Their wrong passwords are tries at
// signing in as the member.
func TestTheLinkAloneDoesNotChangeTheEmail(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	member := getMe(t, s, ada.session()).Member.Id
	token := s.askedEmail(t, ada, "ada@example.com", "mistyped@example.com")

	require.Equal(t, http.StatusBadRequest, s.call(t, http.MethodPost, confirmEmailPath, jsonBody(t, map[string]string{"token": token})).Code)
	require.Equal(t, http.StatusUnauthorized, s.signInFrom(t, stranger, "ada@example.com", "not her password"))
	for range 4 {
		requireRefusal(t, s.confirmEmailWith(t, token, "not her password", "X-Forwarded-For", stranger), http.StatusUnprocessableEntity, "wrong_password")
	}
	requireRefusal(t, s.confirmEmail(t, token, "X-Forwarded-For", stranger), http.StatusTooManyRequests, "too_many_attempts")
	assert.Equal(t, http.StatusTooManyRequests, s.signInFrom(t, stranger, "ada@example.com", testPassword), "one count with sign-in")
	assert.Equal(t, "ada@example.com", s.emailOf(t, member))
	s.askedReset(t, "mistyped@example.com")
	s.noMail(t)

	require.Equal(t, http.StatusNoContent, s.confirmEmail(t, token, "X-Forwarded-For", home).Code, "the link still works for the member")
	assert.Equal(t, "mistyped@example.com", s.emailOf(t, member))
	assert.NotContains(t, s.logs.Text(), "not her password")
}

// A reset asked for the address a member is just leaving: the worker waits
// for the change, then sends nothing there.
func TestAResetRacingAnEmailChangeSendsNothingToTheEarlierAddress(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	member := getMe(t, s, ada.session()).Member.Id
	rec := s.during(t, func(ctx context.Context) error {
		if err := postgres.NewMemberRepository().HoldExclusive(ctx, member); err != nil {
			return err
		}
		return postgres.NewCredentialRepository().SetEmail(ctx, member, "new@example.com", s.clock.Now())
	}, func() *httptest.ResponseRecorder { return s.askReset(t, "ada@example.com") })
	requireAccepted(t, rec)
	s.noMail(t)
	assert.Zero(t, s.rows(t, "password_resets"))
	assert.Empty(t, s.logs.AtLevel("ERROR"))
}

// Without room for the email that tells the member, nothing changes, and
// nothing is used up.
func TestAFullMailQueueChangesNothingOfTheAccount(t *testing.T) {
	t.Parallel()
	sender := newHeldSender()
	s := newAppStackSending(t, proxiedConfig(), cheapHashing, sender.mailbox, sender)
	t.Cleanup(sender.open)
	ada := s.newMember(t, "ada@example.com")
	member := getMe(t, s, ada.session()).Member.Id
	token := s.askedEmail(t, ada, "ada@example.com", "new@example.com")

	// Every worker waits on a send to the member, and jobs behind them fill
	// the queue.
	sender.hold()
	for i := range service.MailWorkers {
		s.askedReset(t, "ada@example.com", "X-Forwarded-For", fmt.Sprintf("198.51.100.%d", 100+i))
		s.clock.Advance(time.Minute)
	}
	for i := 0; ; i++ {
		require.Less(t, i, 40, "the queue fills up")
		if s.askReset(t, fmt.Sprintf("someone-%d@example.com", i), "X-Forwarded-For", fmt.Sprintf("203.0.113.%d", i+1)).Code == http.StatusServiceUnavailable {
			break
		}
	}
	for range 11 { // more than the limits allow: a refused one is not counted
		requireRefusal(t, s.changePassword(t, ada, testPassword, newPassword), http.StatusServiceUnavailable, "unavailable")
	}
	requireRefusal(t, s.requestEmail(t, ada, testPassword, "other@example.com"), http.StatusServiceUnavailable, "unavailable")
	requireRefusal(t, s.confirmEmail(t, token), http.StatusServiceUnavailable, "unavailable")
	assert.Equal(t, "ada@example.com", s.emailOf(t, member))
	assert.Equal(t, "new@example.com", string(s.waitingEmail(t, ada).Email))
	assert.True(t, s.signedIn(t, ada))

	sender.open()
	require.Eventually(t, s.mailIdle, 10*time.Second, 10*time.Millisecond)
	require.Equal(t, http.StatusNoContent, s.confirmEmail(t, token).Code)
	require.Equal(t, http.StatusNoContent, s.changePassword(t, ada, testPassword, newPassword).Code)
}

// heldSender delivers to mailbox, but not between hold and open.
type heldSender struct {
	mailbox capturedMail
	mu      sync.Mutex
	gate    chan struct{}
}

func newHeldSender() *heldSender {
	gate := make(chan struct{})
	close(gate)
	return &heldSender{mailbox: make(capturedMail, 32), gate: gate}
}

func (h *heldSender) hold() {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.gate = make(chan struct{})
}

func (h *heldSender) open() {
	h.mu.Lock()
	defer h.mu.Unlock()
	select {
	case <-h.gate:
	default:
		close(h.gate)
	}
}

func (h *heldSender) Send(ctx context.Context, m mail.Message) error {
	h.mu.Lock()
	gate := h.gate
	h.mu.Unlock()
	select {
	case <-gate:
		return h.mailbox.Send(ctx, m)
	case <-ctx.Done():
		return ctx.Err()
	}
}

func TestTriesAtAConfirmationLinkAreLimitedPerAddress(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	for range 20 {
		requireRefusal(t, s.confirmEmail(t, strings.Repeat("A", 43), "X-Forwarded-For", stranger), http.StatusGone, "email_change_link_unusable")
	}
	assert.Equal(t, http.StatusTooManyRequests, s.confirmEmail(t, strings.Repeat("A", 43), "X-Forwarded-For", stranger).Code)
	assert.Equal(t, http.StatusGone, s.confirmEmail(t, strings.Repeat("A", 43), "X-Forwarded-For", home).Code)
}

// Two members hold a working link to one address, and open them at once: one
// member has the address, the other keeps theirs.
func TestTwoMembersConfirmingOneAddress(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	tokens := []string{
		s.askedEmail(t, ada, "ada@example.com", "shared@example.com"),
	}
	s.clock.Advance(time.Minute)
	tokens = append(tokens,
		s.askedEmail(t, kim, "kim@example.com", "shared@example.com"))
	codes := make([]int, 2)
	var wg sync.WaitGroup
	for i, token := range tokens {
		wg.Go(func() { codes[i] = s.confirmEmail(t, token).Code })
	}
	wg.Wait()
	assert.ElementsMatch(t, []int{http.StatusNoContent, http.StatusGone}, codes)
	assert.Equal(t, 1, s.rows(t, "credentials WHERE email = 'shared@example.com'"))
}

// One link opened many times at once works once.
func TestOneConfirmationLinkWorksOnce(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	token := s.askedEmail(t, ada, "ada@example.com", "new@example.com")
	codes := make([]int, 5)
	var wg sync.WaitGroup
	for i := range codes {
		wg.Go(func() { codes[i] = s.confirmEmail(t, token).Code })
	}
	wg.Wait()
	ok := 0
	for _, c := range codes {
		if c == http.StatusNoContent {
			ok++
		} else {
			assert.Equal(t, http.StatusGone, c)
		}
	}
	assert.Equal(t, 1, ok)
	assert.Equal(t, "ada@example.com", s.mailbox.receive(t).To)
	s.noMail(t)
}

// An address invited after the link was sent belongs to the invite.
func TestAnAddressInvitedMeanwhileIsNotTaken(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	token := s.askedEmail(t, kim, "kim@example.com", "new@example.com")
	membersAPI{s, ada.session()}.invite(t, "Lee", "new@example.com")
	invite := inviteToken(t, s.mailbox.receive(t))
	requireRefusal(t, s.confirmEmail(t, token), http.StatusGone, "email_change_link_unusable")
	s.noMail(t)
	s.join(t, invite, testPassword)
}

// A member removed with a change waiting takes it with them.
func TestRemovingAMemberEndsTheirEmailChange(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	id := getMe(t, s, kim.session()).Member.Id
	token := s.askedEmail(t, kim, "kim@example.com", "new@example.com")
	require.Equal(t, http.StatusNoContent, s.asBrowser(t, ada, http.MethodDelete, "/api/v1/members/"+id.String(), "").Code)
	assert.Zero(t, s.rows(t, "email_changes"))
	requireRefusal(t, s.confirmEmail(t, token), http.StatusGone, "email_change_link_unusable")
}

// A reset by emailed link ends a waiting change: whoever knew the earlier
// password may have asked for it.
func TestAResetEndsAWaitingEmailChange(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	token := s.askedEmail(t, ada, "ada@example.com", "new@example.com")
	s.askedReset(t, "ada@example.com")
	require.Equal(t, http.StatusCreated, s.resetPassword(t, resetToken(t, s.mailbox.receive(t)), newPassword).Code)
	requireRefusal(t, s.confirmEmail(t, token), http.StatusGone, "email_change_link_unusable")
}

func TestTheSweepDeletesEmailChangesThatRanOut(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	s.askedEmail(t, ada, "ada@example.com", "new@example.com")
	_, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Equal(t, 1, s.rows(t, "email_changes"))
	s.clock.Advance(2 * time.Hour)
	_, err = s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.Zero(t, s.rows(t, "email_changes"))
}
