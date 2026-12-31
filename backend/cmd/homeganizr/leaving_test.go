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
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

// A member deletes their own account, and the owner hands the household over
// (docs/product.md, "Me" and "Members and invites").

const (
	deletionPath = "/api/v1/me/deletion"
	ownerPath    = "/api/v1/household/owner"
)

func (s appStack) deleteAccount(t *testing.T, b *browser, password string) *httptest.ResponseRecorder {
	t.Helper()
	return s.asBrowser(t, b, http.MethodPost, deletionPath, jsonBody(t, map[string]string{"password": password}))
}

func (s appStack) handOver(t *testing.T, b *browser, to uuid.UUID, password string) *httptest.ResponseRecorder {
	t.Helper()
	return s.asBrowser(t, b, http.MethodPut, ownerPath, jsonBody(t, map[string]string{"member_id": to.String(), "password": password}))
}

func (s appStack) removeAs(t *testing.T, b *browser, member uuid.UUID) *httptest.ResponseRecorder {
	t.Helper()
	return s.asBrowser(t, b, http.MethodDelete, "/api/v1/members/"+member.String(), "")
}

func (s appStack) idOf(t *testing.T, b *browser) uuid.UUID {
	t.Helper()
	return getMe(t, s, b.session()).Member.Id
}

// theOwner is the one owner, who is a current member with a credential.
func (s appStack) theOwner(t *testing.T) uuid.UUID {
	t.Helper()
	rows, err := s.owner.Query(t.Context(), `SELECT m.id FROM members m JOIN credentials c ON c.member_id = m.id
		WHERE m.owner AND m.deleted_at IS NULL`)
	require.NoError(t, err)
	defer rows.Close()
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		require.NoError(t, rows.Scan(&id))
		ids = append(ids, id)
	}
	require.NoError(t, rows.Err())
	require.Len(t, ids, 1, "exactly one owner")
	return ids[0]
}

// noHalfRemoval checks that a removed member has nothing left that works, and
// that nobody else lost anything of theirs.
func (s appStack) noHalfRemoval(t *testing.T) {
	t.Helper()
	var n int
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT
		(SELECT count(*) FROM members m LEFT JOIN credentials c ON c.member_id = m.id WHERE (m.deleted_at IS NULL) <> (c.member_id IS NOT NULL))
		+ (SELECT count(*) FROM members m JOIN sessions s ON s.member_id = m.id WHERE m.deleted_at IS NOT NULL)
		+ (SELECT count(*) FROM members m JOIN devices d ON d.member_id = m.id WHERE m.deleted_at IS NOT NULL)
		+ (SELECT count(*) FROM members m JOIN agent_tokens a ON a.member_id = m.id WHERE m.deleted_at IS NOT NULL)
		+ (SELECT count(*) FROM members m JOIN tasks k ON k.assignee_id = m.id WHERE m.deleted_at IS NOT NULL)`).Scan(&n))
	assert.Zero(t, n, "no half state")
}

// holding are the tables with a row that holds the text, whatever its case.
func (s appStack) holding(t *testing.T, text string) []string {
	t.Helper()
	rows, err := s.owner.Query(t.Context(), `SELECT relname::text FROM pg_class
		WHERE relnamespace = 'public'::regnamespace AND relkind IN ('r', 'p') AND relname NOT LIKE 'goose_db_version%' ORDER BY 1`)
	require.NoError(t, err)
	tables, err := pgx.CollectRows(rows, pgx.RowTo[string])
	require.NoError(t, err)
	var found []string
	for _, table := range tables {
		if s.rows(t, table+` r WHERE strpos(lower(to_jsonb(r)::text), '`+strings.ToLower(text)+`') > 0`) > 0 {
			found = append(found, table)
		}
	}
	return found
}

func TestAMemberDeletesTheirAccount(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.newMember(t, "ada@example.com")
	laptop := s.invitedMember(t, ada, "Kim", "kim@example.com")
	kimID := s.idOf(t, laptop)
	phone := newBrowser()
	require.Equal(t, http.StatusOK, s.signInAs(t, phone, "198.51.100.20", "kim@example.com", testPassword).Code)
	secret := agentsAPI{s.appStack, laptop.session()}.create(t, `{"name":"Bot","access":"read"}`).Secret
	require.Equal(t, http.StatusOK, s.rawMCP(t, "Authorization", "Bearer "+secret).Code)
	s.askedReset(t, "kim@example.com")
	resetLink := resetToken(t, s.mailbox.receive(t))
	confirmLink := s.askedEmail(t, laptop, "kim@example.com", "new@example.com")
	kim := tasksAPI{s.appStack, laptop.session()}
	s.clock.Advance(time.Minute) // past the wait between two emails to one address
	membersAPI{s.appStack, ada.session()}.invite(t, "Kim", "kim@example.com") // nothing says that they are a member
	s.mailbox.receive(t)
	require.Subset(t, s.holding(t, "kim"), []string{"members", "credentials", "invites"})
	assigned := kim.create(t, taskBody(t, "Bins", "noDate", "", map[string]any{"assignee_id": kimID}))
	adaLive, laptopLive, phoneLive := s.open(t, ada.session()), s.open(t, laptop.session()), s.open(t, phone.session())
	copied := laptop.copyOf()

	rec := s.deleteAccount(t, laptop, testPassword)
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	laptop.learn(rec)
	assert.Nil(t, laptop.session(), "the session cookie is cleared")
	assert.Equal(t, "session.ended", laptopLive.next(t).typ)
	assert.Equal(t, "session.ended", phoneLive.next(t).typ)
	assert.ElementsMatch(t, []string{"members.changed", "tasks.changed", "invites.changed"},
		[]string{adaLive.next(t).typ, adaLive.next(t).typ, adaLive.next(t).typ})
	assert.Empty(t, membersAPI{s.appStack, ada.session()}.invites(t))
	for _, private := range []string{"kim", "new@example.com", "Bot"} {
		assert.Empty(t, s.holding(t, private), private)
	}
	assert.False(t, s.signedIn(t, copied))
	assert.False(t, s.signedIn(t, phone))
	assert.Equal(t, http.StatusUnauthorized, s.rawMCP(t, "Authorization", "Bearer "+secret).Code)
	assert.True(t, s.signedIn(t, ada))
	s.noHalfRemoval(t)

	m := s.mailbox.receive(t)
	assert.Equal(t, "kim@example.com", m.To, "the address they had, not the one that waited")
	assert.Equal(t, "Your Homeganizr account was deleted", m.Subject)
	assert.Empty(t, m.Link)
	assert.NotContains(t, m.Text, "http")
	s.noMail(t)

	assert.Zero(t, s.rows(t, "email_changes"))
	requireRefusal(t, s.confirmEmail(t, confirmLink), http.StatusGone, "email_change_link_unusable")
	requireRefusal(t, s.resetPassword(t, resetLink, newPassword), http.StatusGone, "password_reset_link_unusable")
	requireRefusal(t, s.signInAs(t, newBrowser(), home, "kim@example.com", testPassword), http.StatusUnauthorized, "invalid_credentials")

	assert.Len(t, membersAPI{s.appStack, ada.session()}.members(t), 1)
	got := tasksAPI{s.appStack, ada.session()}.do(t, http.MethodGet, "/api/v1/tasks/"+assigned.ID, "")
	require.Equal(t, http.StatusOK, got.Code)
	var task taskView
	require.NoError(t, json.Unmarshal(got.Body.Bytes(), &task))
	assert.Nil(t, task.AssigneeID, "their task stays, with nobody on it")

	text := s.logs.Text()
	for _, private := range []string{testPassword, "kim@example.com", secret, copied.session().Value} {
		assert.NotContains(t, text, private)
	}

	// The address is free again.
	s.clock.Advance(time.Minute)
	again := s.invitedMember(t, ada, "Kim", "kim@example.com")
	assert.NotEqual(t, kimID, s.idOf(t, again))
}

func TestDeletingAnAccountIsChecked(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	requireRefusal(t, s.deleteAccount(t, ada, testPassword), http.StatusConflict, "last_member")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	requireRefusal(t, s.deleteAccount(t, ada, testPassword), http.StatusConflict, "owner_must_hand_over")
	requireRefusal(t, s.deleteAccount(t, ada, "not the password"), http.StatusConflict, "owner_must_hand_over")

	assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodPost, deletionPath, jsonBody(t, map[string]string{"password": testPassword})).Code)
	requireRefusal(t, s.call(t, http.MethodPost, deletionPath, jsonBody(t, map[string]string{"password": testPassword}),
		"Cookie", kim.header(), "Sec-Fetch-Site", "cross-site"), http.StatusForbidden, "cross_origin")
	requireRefusal(t, s.asBrowser(t, kim, http.MethodPost, deletionPath, `{}`), http.StatusBadRequest, "invalid_request")

	// Wrong tries are the device's own count, as for the other questions.
	for range 4 {
		requireRefusal(t, s.deleteAccount(t, kim, "not the password"), http.StatusUnprocessableEntity, "wrong_password")
	}
	requireRefusal(t, s.changePassword(t, kim, "not the password", newPassword), http.StatusUnprocessableEntity, "wrong_password")
	rec := s.deleteAccount(t, kim, testPassword)
	requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_attempts")
	assert.NotEmpty(t, rec.Header().Get("Retry-After"))
	assert.True(t, s.signedIn(t, kim))
	assert.Equal(t, 2, len(membersAPI{s, ada.session()}.members(t)))
	s.noMail(t)
	s.clock.Advance(time.Minute)
	assert.Equal(t, http.StatusNoContent, s.deleteAccount(t, kim, testPassword).Code)
	s.mailbox.receive(t)
	requireRefusal(t, s.deleteAccount(t, ada, testPassword), http.StatusConflict, "last_member")
}

func TestTheOwnerHandsTheHouseholdOver(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	lou := s.invitedMember(t, ada, "Lou", "lou@example.com")
	adaID, kimID := s.idOf(t, ada), s.idOf(t, kim)
	waiting := membersAPI{s.appStack, ada.session()}.invite(t, "Max", "max@example.com")
	s.mailbox.receive(t)
	before := getMe(t, s.appStack, kim.session())
	adaLive, kimLive, louLive := s.open(t, ada.session()), s.open(t, kim.session()), s.open(t, lou.session())

	rec := s.handOver(t, ada, kimID, testPassword)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	me := decodeMe(t, rec)
	assert.Equal(t, adaID, me.Member.Id)
	assert.False(t, me.Member.Owner)
	assert.Equal(t, me, getMe(t, s.appStack, ada.session()), "the answer is what a read returns")
	now := getMe(t, s.appStack, kim.session())
	assert.True(t, now.Member.Owner)
	assert.Greater(t, now.Version, before.Version)
	assert.Equal(t, kimID, s.theOwner(t))

	assert.ElementsMatch(t, []string{"me.updated", "members.changed"}, []string{adaLive.next(t).typ, adaLive.next(t).typ})
	assert.ElementsMatch(t, []string{"me.updated", "members.changed", "invites.changed"},
		[]string{kimLive.next(t).typ, kimLive.next(t).typ, kimLive.next(t).typ})
	assert.Equal(t, "members.changed", louLive.next(t).typ)
	for _, m := range membersAPI(membersAPI{s.appStack, lou.session()}).members(t) {
		assert.Equal(t, m.Id == kimID, m.Owner, m.Name)
	}

	for _, to := range []string{"ada@example.com", "kim@example.com"} {
		m := s.mailbox.receive(t)
		assert.Equal(t, to, m.To)
		assert.Empty(t, m.Link)
	}

	// What only the owner may do goes with it, the waiting invites included.
	former, owner := membersAPI{s.appStack, ada.session()}, membersAPI{s.appStack, kim.session()}
	requireRefusal(t, former.do(t, http.MethodGet, "/api/v1/invites", ""), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, former.do(t, http.MethodPost, "/api/v1/invites", inviteBody(t, "Pat", "pat@example.com")), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, former.do(t, http.MethodPatch, "/api/v1/household", `{"time_zone":"Europe/Paris"}`), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, former.do(t, http.MethodPatch, agentSettingsPath, `{"enabled":false}`), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, s.removeAs(t, ada, kimID), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, s.handOver(t, ada, adaID, testPassword), http.StatusForbidden, "not_household_owner")
	invites := owner.invites(t)
	require.Len(t, invites, 1)
	assert.Equal(t, waiting.Id, invites[0].Id)
	assert.Equal(t, http.StatusOK, owner.do(t, http.MethodPatch, agentSettingsPath, `{"enabled":true}`).Code)

	// And now the former owner can leave.
	assert.Equal(t, http.StatusNoContent, s.deleteAccount(t, ada, testPassword).Code)
	s.noHalfRemoval(t)
	assert.Equal(t, kimID, s.theOwner(t))
	assert.NotContains(t, s.logs.Text(), testPassword)
}

func TestAHandoverIsChecked(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	lou := s.invitedMember(t, ada, "Lou", "lou@example.com")
	adaID, kimID, louID := s.idOf(t, ada), s.idOf(t, kim), s.idOf(t, lou)
	require.Equal(t, http.StatusNoContent, s.removeAs(t, ada, louID).Code)

	requireRefusal(t, s.handOver(t, kim, kimID, testPassword), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, s.handOver(t, kim, uuid.New(), testPassword), http.StatusForbidden, "not_household_owner")
	requireRefusal(t, s.handOver(t, ada, adaID, testPassword), http.StatusConflict, "already_owner")
	requireRefusal(t, s.handOver(t, ada, uuid.New(), testPassword), http.StatusNotFound, "member_not_found")
	requireRefusal(t, s.handOver(t, ada, louID, testPassword), http.StatusNotFound, "member_not_found")
	requireRefusal(t, s.asBrowser(t, ada, http.MethodPut, ownerPath, `{"member_id":"x","password":"y"}`), http.StatusBadRequest, "invalid_request")
	requireRefusal(t, s.call(t, http.MethodPut, ownerPath, jsonBody(t, map[string]string{"member_id": kimID.String(), "password": testPassword}),
		"Cookie", ada.header(), "Sec-Fetch-Site", "cross-site"), http.StatusForbidden, "cross_origin")
	for range 5 {
		requireRefusal(t, s.handOver(t, ada, kimID, "not the password"), http.StatusUnprocessableEntity, "wrong_password")
	}
	requireRefusal(t, s.handOver(t, ada, kimID, testPassword), http.StatusTooManyRequests, "too_many_attempts")
	assert.Equal(t, adaID, s.theOwner(t))
	s.noMail(t)

	// Back and forth, until the household's limit.
	s.clock.Advance(time.Minute)
	from, to, toID, fromID := ada, kim, kimID, adaID
	for range 10 {
		require.Equal(t, http.StatusOK, s.handOver(t, from, toID, testPassword).Code)
		s.mailbox.receive(t)
		s.mailbox.receive(t)
		from, to, toID, fromID = to, from, fromID, toID
	}
	requireRefusal(t, s.handOver(t, from, toID, testPassword), http.StatusTooManyRequests, "too_many_requests")
	assert.Equal(t, fromID, s.theOwner(t))
	assert.True(t, s.signedIn(t, to))
}

// Without room for the emails, nothing changes.
func TestAFullMailQueueKeepsTheAccountAndTheOwner(t *testing.T) {
	t.Parallel()
	sender := newHeldSender()
	s := newAppStackSending(t, proxiedConfig(), cheapHashing, sender.mailbox, sender)
	t.Cleanup(sender.open)
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	kimID := s.idOf(t, kim)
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
	requireRefusal(t, s.deleteAccount(t, kim, testPassword), http.StatusServiceUnavailable, "unavailable")
	requireRefusal(t, s.handOver(t, ada, kimID, testPassword), http.StatusServiceUnavailable, "unavailable")
	assert.True(t, s.signedIn(t, kim))
	assert.False(t, getMe(t, s, kim.session()).Member.Owner)
}

// No tool deletes an account or changes the owner, and the tools of tokens
// made before a handover still answer, with who is the owner now.
func TestAgentsAfterAHandover(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	kimID := s.idOf(t, kim)
	base := s.served(t)
	adas := agent(t, base, agentsAPI{s, ada.session()}.create(t, `{"name":"A","access":"read_write"}`).Secret)
	kims := agent(t, base, agentsAPI{s, kim.session()}.create(t, `{"name":"K","access":"read_write"}`).Secret)
	for _, tool := range toolcatalog.All() {
		for _, word := range []string{"owner", "account", "deletion"} {
			assert.NotContains(t, strings.ToLower(tool.Name), word)
		}
	}
	require.Equal(t, http.StatusOK, s.handOver(t, ada, kimID, testPassword).Code)
	for _, session := range []struct {
		isOwner bool
		tools   func(name string) (bool, string)
	}{
		{false, func(name string) (bool, string) { return useTool(t, adas, name, nil) }},
		{true, func(name string) (bool, string) { return useTool(t, kims, name, nil) }},
	} {
		failed, text := session.tools("get_me")
		require.False(t, failed, text)
		var me gen.Me
		require.NoError(t, json.Unmarshal([]byte(text), &me))
		assert.Equal(t, session.isOwner, me.Member.Owner)
		failed, text = session.tools("list_members")
		require.False(t, failed, text)
		var members gen.Members
		require.NoError(t, json.Unmarshal([]byte(text), &members))
		require.Len(t, members, 2)
		for _, m := range members {
			assert.Equal(t, m.Id == kimID, m.Owner)
		}
	}
}

// handOverIn is a handover in the transaction of ctx, as the app makes it.
func (s appStack) handOverIn(ctx context.Context, from, to uuid.UUID) error {
	members := postgres.NewMemberRepository()
	if err := members.Lock(ctx); err != nil {
		return err
	}
	if err := postgres.NewHouseholdRepository().HoldShared(ctx); err != nil {
		return err
	}
	return members.HandOver(ctx, from, to, s.clock.Now())
}

// Each request passes its first checks while another change is under way, waits
// for it, and is then judged on what that change left.
func TestLeavingAndHandingOverWaitForEachOther(t *testing.T) {
	t.Parallel()
	type house struct {
		s                   appStack
		ada, kim, lou       *browser
		adaID, kimID, louID uuid.UUID
	}
	for _, tc := range []struct {
		name   string
		change func(ctx context.Context, h house) error
		write  func(t *testing.T, h house) *httptest.ResponseRecorder
		status int
		code   string
		owner  func(h house) uuid.UUID
		mails  int
	}{
		{"a handover behind another one",
			func(ctx context.Context, h house) error { return h.s.handOverIn(ctx, h.adaID, h.louID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.handOver(t, h.ada, h.kimID, testPassword)
			},
			http.StatusForbidden, "not_household_owner", func(h house) uuid.UUID { return h.louID }, 0},
		{"a deletion behind a handover to the member",
			func(ctx context.Context, h house) error { return h.s.handOverIn(ctx, h.adaID, h.kimID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.deleteAccount(t, h.kim, testPassword)
			},
			http.StatusConflict, "owner_must_hand_over", func(h house) uuid.UUID { return h.kimID }, 0},
		{"a handover behind the removal of the member",
			func(ctx context.Context, h house) error { return h.s.removeMember(ctx, h.kimID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.handOver(t, h.ada, h.kimID, testPassword)
			},
			http.StatusNotFound, "member_not_found", func(h house) uuid.UUID { return h.adaID }, 0},
		{"a removal behind a handover to the member",
			func(ctx context.Context, h house) error { return h.s.handOverIn(ctx, h.adaID, h.kimID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.removeAs(t, h.ada, h.kimID)
			},
			http.StatusForbidden, "not_household_owner", func(h house) uuid.UUID { return h.kimID }, 0},
		{"a removal behind a handover to another member",
			func(ctx context.Context, h house) error { return h.s.handOverIn(ctx, h.adaID, h.louID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.removeAs(t, h.ada, h.kimID)
			},
			http.StatusForbidden, "not_household_owner", func(h house) uuid.UUID { return h.louID }, 0},
		{"a deletion behind the removal of the member",
			func(ctx context.Context, h house) error { return h.s.removeMember(ctx, h.kimID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.deleteAccount(t, h.kim, testPassword)
			},
			http.StatusUnauthorized, "not_signed_in", func(h house) uuid.UUID { return h.adaID }, 0},
		{"an invite behind a handover",
			func(ctx context.Context, h house) error { return h.s.handOverIn(ctx, h.adaID, h.kimID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.asBrowser(t, h.ada, http.MethodPost, "/api/v1/invites", inviteBody(t, "Pat", "pat@example.com"))
			},
			http.StatusForbidden, "not_household_owner", func(h house) uuid.UUID { return h.kimID }, 0},
		{"a new time zone behind a handover",
			func(ctx context.Context, h house) error { return h.s.handOverIn(ctx, h.adaID, h.kimID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.asBrowser(t, h.ada, http.MethodPatch, householdPath, `{"time_zone":"Pacific/Auckland"}`)
			},
			http.StatusForbidden, "not_household_owner", func(h house) uuid.UUID { return h.kimID }, 0},
		{"new limits for agents behind a handover",
			func(ctx context.Context, h house) error { return h.s.handOverIn(ctx, h.adaID, h.kimID) },
			func(t *testing.T, h house) *httptest.ResponseRecorder {
				t.Helper()
				return h.s.asBrowser(t, h.ada, http.MethodPatch, agentSettingsPath, `{"enabled":false}`)
			},
			http.StatusForbidden, "not_household_owner", func(h house) uuid.UUID { return h.kimID }, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			s := newAppStack(t, proxiedConfig())
			h := house{s: s, ada: s.newMember(t, "ada@example.com")}
			h.kim, h.lou = s.invitedMember(t, h.ada, "Kim", "kim@example.com"), s.invitedMember(t, h.ada, "Lou", "lou@example.com")
			h.adaID, h.kimID, h.louID = s.idOf(t, h.ada), s.idOf(t, h.kim), s.idOf(t, h.lou)
			rec := s.during(t, func(ctx context.Context) error { return tc.change(ctx, h) },
				func() *httptest.ResponseRecorder { return tc.write(t, h) })
			requireRefusal(t, rec, tc.status, tc.code)
			assert.Equal(t, tc.owner(h), s.theOwner(t))
			s.noHalfRemoval(t)
			s.noMail(t)
			assert.Zero(t, s.rows(t, "invites"))
		})
	}
}

// An invite is not sent again for somebody who hands the household over
// meanwhile.
func TestSendingAgainWaitsForAHandover(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	adaID, kimID := s.idOf(t, ada), s.idOf(t, kim)
	api := membersAPI{s, ada.session()}
	invite := api.invite(t, "Pat", "pat@example.com")
	s.mailbox.receive(t)
	s.clock.Advance(2 * time.Minute) // past the wait between two emails to one address
	rec := s.during(t, func(ctx context.Context) error { return s.handOverIn(ctx, adaID, kimID) },
		func() *httptest.ResponseRecorder { return api.tryResend(t, uuid.UUID(invite.Id)) })
	requireRefusal(t, rec, http.StatusForbidden, "not_household_owner")
	assert.Equal(t, kimID, s.theOwner(t))
}

// A password changed after it was checked is no longer the member's: neither
// change goes through.
func TestLeavingRacingANewPassword(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, proxiedConfig())
	ada := s.newMember(t, "ada@example.com")
	kim := s.invitedMember(t, ada, "Kim", "kim@example.com")
	kimID := s.idOf(t, kim)
	verifier, err := s.passwords.Hash(t.Context(), "set by the reset link")
	require.NoError(t, err)
	for _, tc := range []struct {
		member uuid.UUID
		write  func() *httptest.ResponseRecorder
	}{
		{kimID, func() *httptest.ResponseRecorder { return s.deleteAccount(t, kim, testPassword) }},
		{s.idOf(t, ada), func() *httptest.ResponseRecorder { return s.handOver(t, ada, kimID, testPassword) }},
	} {
		rec := s.during(t, func(ctx context.Context) error {
			if err := postgres.NewMemberRepository().HoldExclusive(ctx, tc.member); err != nil {
				return err
			}
			return postgres.NewCredentialRepository().SetPassword(ctx, tc.member, verifier, s.clock.Now())
		}, tc.write)
		requireRefusal(t, rec, http.StatusUnprocessableEntity, "wrong_password")
	}
	assert.Len(t, membersAPI{s, ada.session()}.members(t), 2)
	assert.NotEqual(t, kimID, s.theOwner(t))
	s.noMail(t)
}

// Everything at once, some times over: no failure of the server, one owner and
// no half state, whichever comes first.
func TestLeavingAndHandingOverAtOnce(t *testing.T) {
	t.Parallel()
	for round := range 6 {
		t.Run(fmt.Sprint(round), func(t *testing.T) {
			t.Parallel()
			s := newAppStack(t, proxiedConfig())
			ada := s.newMember(t, "ada@example.com")
			kim, lou := s.invitedMember(t, ada, "Kim", "kim@example.com"), s.invitedMember(t, ada, "Lou", "lou@example.com")
			adaTablet := newBrowser()
			require.Equal(t, http.StatusOK, s.signInAs(t, adaTablet, home, "ada@example.com", testPassword).Code)
			kimID, louID := s.idOf(t, kim), s.idOf(t, lou)
			writes := []func() *httptest.ResponseRecorder{
				func() *httptest.ResponseRecorder { return s.handOver(t, ada, kimID, testPassword) },
				func() *httptest.ResponseRecorder { return s.handOver(t, adaTablet, louID, testPassword) },
				func() *httptest.ResponseRecorder { return s.deleteAccount(t, kim, testPassword) },
				func() *httptest.ResponseRecorder { return s.deleteAccount(t, kim.copyOf(), testPassword) },
				func() *httptest.ResponseRecorder { return s.removeAs(t, ada, kimID) },
				func() *httptest.ResponseRecorder { return s.removeAs(t, adaTablet, louID) },
				func() *httptest.ResponseRecorder {
					return s.asBrowser(t, ada, http.MethodPatch, "/api/v1/household", `{"time_zone":"Europe/Paris"}`)
				},
			}
			answers := make([]*httptest.ResponseRecorder, len(writes))
			var wg sync.WaitGroup
			for i, write := range writes {
				wg.Go(func() { answers[i] = write() })
			}
			wg.Wait()
			for i, rec := range answers {
				assert.Less(t, rec.Code, 500, "%d: %s", i, rec.Body.String())
			}
			assert.False(t, answers[0].Code == http.StatusOK && answers[1].Code == http.StatusOK, "one handover from Ada at most")
			s.theOwner(t)
			s.noHalfRemoval(t)
			assert.Empty(t, s.logs.Find("handler failed"))
		})
	}
}
