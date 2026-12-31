package postgres

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// strings reads one column of text.
func (d testDB) strings(t *testing.T, sql string, args ...any) []string {
	t.Helper()
	rows, err := d.owner.Query(t.Context(), sql, args...)
	require.NoError(t, err)
	out, err := pgx.CollectRows(rows, pgx.RowTo[string])
	require.NoError(t, err)
	return out
}

// holding are the tables with a row that holds the text, whatever its case.
func (d testDB) holding(t *testing.T, text string) []string {
	t.Helper()
	var found []string
	for _, table := range d.strings(t, `SELECT relname::text FROM pg_class
		WHERE relnamespace = 'public'::regnamespace AND relkind IN ('r', 'p') AND relname NOT LIKE 'goose_db_version%' ORDER BY 1`) {
		if count(t, t.Context(), d.owner, `SELECT count(*) FROM `+table+` r WHERE strpos(lower(to_jsonb(r)::text), lower($1)) > 0`, text) > 0 {
			found = append(found, table)
		}
	}
	return found
}

// ofMembers are the tables whose rows belong to a member.
func (d testDB) ofMembers(t *testing.T) []string {
	t.Helper()
	return d.strings(t, `SELECT c.relname::text FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid
		WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') AND a.attname = 'member_id' AND NOT a.attisdropped ORDER BY 1`)
}

func (d testDB) remove(t *testing.T, member, actor uuid.UUID) error {
	t.Helper()
	return d.in(t, func(ctx context.Context) error {
		if err := NewTaskRepository().Lock(ctx); err != nil {
			return err
		}
		return NewMemberRepository().Delete(ctx, member, actor, at)
	})
}

// connect gives the member an assistant with the name, connected with an
// approval that is still there.
func (d testDB) connect(t *testing.T, member uuid.UUID, name string) {
	t.Helper()
	secret := func(of string) []byte { return bytes32(member.String()[:20] + of) }
	r, connection := NewAgentConnectionRepository(), newID()
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := r.CreateApproval(ctx, store.NewOAuthApproval{
			ProofHash: secret("proof"), CookieHash: secret("cookie"), MemberID: member, ClientID: "hgc_x",
			ReturnTo: "https://assistant.example/back", CodeChallenge: strings.Repeat("c", 43),
			Asked: store.AgentAccessRead, CreatedAt: at, ExpiresAt: at.Add(time.Minute),
		}); err != nil {
			return err
		}
		if err := r.NameClient(ctx, secret("proof"), name, nil); err != nil {
			return err
		}
		if err := r.Approve(ctx, secret("proof"), store.AgentAccessRead, secret("code"), at.Add(time.Minute)); err != nil {
			return err
		}
		if err := r.CreateConnection(ctx, store.NewOAuthConnection{
			ID: connection, MemberID: member, ClientID: "hgc_x", ClientName: name, Access: store.AgentAccessRead, Tools: []string{"get_now"},
			FamilyHash: secret("family"), RefreshHash: secret("refresh"), RefreshExpiresAt: at.Add(time.Hour),
			AccessHash: secret("access"), AccessExpiresAt: at.Add(time.Minute), CreatedAt: at, ExpiresAt: at.Add(time.Hour),
		}); err != nil {
			return err
		}
		return r.UseCode(ctx, secret("code"), connection)
	}))
}

// A member who has something in every table that can hold something of theirs
// is removed, by the owner or by themselves: no table names them or holds an
// address of theirs, and none but their emptied row knows their id. A new table
// with a member_id fails here until the member has a row in it, and then until
// Delete deletes it.
func TestARemovedMemberLeavesNothingThatSaysWhoTheyWere(t *testing.T) {
	for _, byThemselves := range []bool{false, true} {
		d := newTestDB(t)
		sam := d.household(t, "sam@example.com")
		kim := d.addMember(t, "Kim Quill", "lime")
		d.addCredential(t, kim, "quill@example.com")
		d.addToken(t, sam, tokenHash("sam"), at)
		d.session(t, sam, "sam's")
		d.addToken(t, kim, tokenHash("kim"), at)
		d.exec(t, `UPDATE agent_tokens SET name = 'Quill laptop' WHERE member_id = $1`, kim)
		d.session(t, kim, "kim's")
		phone, _ := d.device(t, kim, "kim's phone")
		removed, _ := d.device(t, kim, "a phone they removed")
		d.exec(t, `UPDATE devices SET removed_at = now(), removed_by = $2, marker_hash = NULL WHERE id = $1`, removed, kim)
		require.NoError(t, d.issueReset(t, kim, resetHash("kim")))
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			if err := NewEmailChangeRepository().Put(ctx, store.EmailChange{MemberID: kim, Email: "quill.new@example.com", ExpiresAt: at.Add(time.Hour)}, bytes32("change"), at); err != nil {
				return err
			}
			two := NewTwoStepRepository()
			if err := two.PutSetup(ctx, kim, bytes32("secret")[:20], at, at.Add(time.Minute)); err != nil {
				return err
			}
			if err := two.Confirm(ctx, kim, 1, at); err != nil {
				return err
			}
			if err := two.ReplaceRecoveryCodes(ctx, kim, [][]byte{bytes32("code")}); err != nil {
				return err
			}
			return two.CreateSecondStep(ctx, store.NewSecondStep{
				ProofHash: bytes32("proof"), CookieHash: bytes32("cookie"), MemberID: kim, DeviceID: &phone, At: at, ExpiresAt: at.Add(time.Minute),
			})
		}))
		d.connect(t, kim, "Quill's assistant")
		d.connect(t, sam, "Sam's assistant")
		// Withdrawn before they joined with another address, which they then
		// changed; and one that waits at the address they have now.
		d.addInvite(t, "quill.old@example.com", inviteHash("old"))
		d.exec(t, `UPDATE invites SET name = 'Quill', deleted_at = $1, deleted_by = $2`, at, sam)
		d.addInvite(t, "quill@example.com", inviteHash("waiting"))
		// Lee asked for their address, and Max for another one.
		lee, other := d.addMember(t, "Lee", "sky"), d.addMember(t, "Max", "violet")
		for member, email := range map[uuid.UUID]string{lee: "quill@example.com", other: "max.new@example.com"} {
			require.NoError(t, d.in(t, func(ctx context.Context) error {
				return NewEmailChangeRepository().Put(ctx, store.EmailChange{MemberID: member, Email: email, ExpiresAt: at.Add(time.Hour)}, bytes32(email), at)
			}))
		}
		others := d.addInvite(t, "max@example.com", inviteHash("max"))
		d.addTask(t, store.TaskFields{Title: "Bins", Schedule: onDay, AssigneeID: &kim})
		task, acted := d.addTask(t, store.TaskFields{Title: "Plants", Schedule: noDate})
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			return NewOccurrenceRepository().Close(ctx, acted.ID, store.Action{State: schedule.Done, On: tomorrow, By: &kim, At: at})
		}))

		theirs := d.ofMembers(t)
		require.Contains(t, theirs, "credentials", "the tables are found")
		for _, table := range theirs {
			require.NotZero(t, count(t, t.Context(), d.owner, `SELECT count(*) FROM `+table+` WHERE member_id = $1`, kim), "the test gives the member a row in %s", table)
		}
		require.Subset(t, d.holding(t, "quill"), []string{"members", "credentials", "email_changes", "invites", "agent_tokens", "oauth_connections", "oauth_approvals"})

		actor := sam
		if byThemselves {
			actor = kim
		}
		require.NoError(t, d.remove(t, kim, actor))

		assert.Empty(t, d.holding(t, "quill"))
		assert.Equal(t, []string{"members"}, d.holding(t, kim.String()), "their id")
		assert.Equal(t, []string{""}, d.strings(t, `SELECT concat(name, time_format) FROM members WHERE id = $1`, kim))
		assert.Equal(t, []string{others.ID.String()}, d.strings(t, `SELECT id::text FROM invites`), "another person's invite waits as before")
		assert.Equal(t, []string{other.String()}, d.strings(t, `SELECT member_id::text FROM email_changes`), "another person's change waits as before")
		for _, table := range []string{"credentials", "devices", "sessions", "agent_tokens", "oauth_connections", "oauth_approvals"} {
			assert.Equal(t, []string{sam.String()}, d.strings(t, `SELECT member_id::text FROM `+table), table)
		}
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			done, err := NewOccurrenceRepository().ListCompletions(ctx, task.ID)
			require.NoError(t, err)
			require.Len(t, done, 1, "what they did stays")
			assert.Nil(t, done[0].MemberID, "done by a former member")
			return nil
		}))

		// The address and the name are free.
		d.addInvite(t, "quill@example.com", inviteHash("again"))
		d.addCredential(t, d.addMember(t, "Kim Quill", "lime"), "quill@example.com")
	}
}

// Somebody joins with an invite at the address of a member who is being
// removed. The removal waits for the join, which is refused: the address is
// still taken. Neither waits for the other in turn.
func TestRemovingAMemberWaitsForAJoinAtTheirAddress(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	kim := d.addMember(t, "Kim", "lime")
	d.addCredential(t, kim, "kim@example.com")
	invite := d.addInvite(t, "kim@example.com", inviteHash("waiting"))
	again := newID()

	var removal <-chan error
	err := d.in(t, func(ctx context.Context) error {
		if _, err := NewInviteRepository().Use(ctx, invite.ID, inviteHash("waiting")); err != nil {
			return err
		}
		removal = inBackground(func() error { return d.remove(t, kim, sam) }) //nolint:contextcheck // a transaction of its own
		waitsForALock(t, d, 1, "the removal waits for the invite") //nolint:contextcheck // it looks from outside the transaction
		if _, err := NewMemberRepository().Create(ctx, store.NewMember{ID: again, Name: "Kim", Colour: "sky", Language: "en", CreatedAt: at}); err != nil {
			return err
		}
		return NewCredentialRepository().Create(ctx, store.Credential{MemberID: again, Email: "kim@example.com", PasswordHash: "$argon2id$x"}, at)
	})
	require.ErrorIs(t, err, store.ErrEmailInUse)
	require.NoError(t, finished(t, removal))
	assert.Empty(t, d.holding(t, "kim"))
}
