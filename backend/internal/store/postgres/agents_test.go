package postgres

import (
	"context"
	"crypto/sha256"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func tokenHash(label string) []byte {
	sum := sha256.Sum256([]byte("agent token " + label))
	return sum[:]
}

// addToken stores a token of member, through the application role,
// created at created and lasting a week.
func (d testDB) addToken(t *testing.T, member uuid.UUID, hash []byte, created time.Time) store.NewAgentToken {
	t.Helper()
	tok := store.NewAgentToken{
		ID: newID(), MemberID: member, TokenHash: hash, Name: "Kitchen assistant", Access: store.AgentAccessRead,
		Tools: []string{"get_now", "list_tasks"}, CreatedAt: created, ExpiresAt: created.Add(7 * 24 * time.Hour),
	}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewAgentTokenRepository().Create(ctx, tok)
	}))
	return tok
}

// byHash looks a token up as the agent endpoint does.
func (d testDB) byHash(t *testing.T, hash []byte) (store.AgentTokenGrant, error) {
	t.Helper()
	var g store.AgentTokenGrant
	err := d.in(t, func(ctx context.Context) error {
		var err error
		g, err = NewAgentTokenRepository().GetByHash(ctx, hash)
		return err
	})
	return g, err
}

func TestAgentTokenRepository(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "owner@example.com")
	tokens := NewAgentTokenRepository()

	first := d.addToken(t, member, tokenHash("first"), at)
	second := d.addToken(t, member, tokenHash("second"), at.Add(time.Minute))

	// The hash finds its token, with whose it is and what it gives.
	g, err := d.byHash(t, tokenHash("first"))
	require.NoError(t, err)
	assert.Equal(t, store.AgentTokenGrant{
		ID: first.ID, MemberID: member, Access: store.AgentAccessRead,
		Tools: []string{"get_now", "list_tasks"}, ExpiresAt: first.ExpiresAt,
	}, normalise(g))
	_, err = d.byHash(t, tokenHash("nope"))
	require.ErrorIs(t, err, store.ErrNotFound)

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		require.NoError(t, NewMemberRepository().HoldExclusive(ctx, member))
		require.ErrorIs(t, NewMemberRepository().HoldExclusive(ctx, newID()), store.ErrNotFound)

		n, err := tokens.CountActive(ctx, member, at.Add(time.Hour))
		require.NoError(t, err)
		assert.Equal(t, 2, n)
		n, err = tokens.CountActive(ctx, member, first.ExpiresAt)
		require.NoError(t, err)
		assert.Equal(t, 1, n, "a token is expired at its expiry instant")

		list, err := tokens.List(ctx, member, at.Add(time.Hour), at, 100)
		require.NoError(t, err)
		require.Len(t, list, 2)
		assert.Equal(t, second.ID, list[0].ID, "the newest first")
		assert.Equal(t, "Kitchen assistant", list[0].Name)

		got, err := tokens.Get(ctx, member, first.ID)
		require.NoError(t, err)
		assert.Nil(t, got.RevokedAt)
		_, err = tokens.Get(ctx, newID(), first.ID)
		require.ErrorIs(t, err, store.ErrNotFound, "another member's token is not found")

		// Revoking marks it once.
		revoked, err := tokens.Revoke(ctx, member, first.ID, at.Add(time.Hour))
		require.NoError(t, err)
		assert.True(t, revoked)
		revoked, err = tokens.Revoke(ctx, member, first.ID, at.Add(2*time.Hour))
		require.NoError(t, err)
		assert.False(t, revoked)
		revoked, err = tokens.Revoke(ctx, newID(), second.ID, at.Add(time.Hour))
		require.NoError(t, err)
		assert.False(t, revoked, "not another member's token")
		n, err = tokens.CountActive(ctx, member, at.Add(time.Hour))
		require.NoError(t, err)
		assert.Equal(t, 1, n)

		// Touch writes the last use only when the one recorded is older.
		require.NoError(t, tokens.Touch(ctx, second.ID, at.Add(time.Hour), at))
		require.NoError(t, tokens.Touch(ctx, second.ID, at.Add(90*time.Minute), at.Add(30*time.Minute)))
		got, err = tokens.Get(ctx, member, second.ID)
		require.NoError(t, err)
		require.NotNil(t, got.LastUsedAt)
		assert.Equal(t, at.Add(time.Hour), got.LastUsedAt.UTC(), "a use within the hour is not written again")
		require.NoError(t, tokens.Touch(ctx, second.ID, at.Add(3*time.Hour), at.Add(2*time.Hour)))
		got, err = tokens.Get(ctx, member, second.ID)
		require.NoError(t, err)
		assert.Equal(t, at.Add(3*time.Hour), got.LastUsedAt.UTC())
		return nil
	}))
	var revokedAt time.Time
	var revokedBy uuid.UUID
	require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT revoked_at, revoked_by FROM agent_tokens WHERE id = $1`, first.ID).Scan(&revokedAt, &revokedBy))
	assert.Equal(t, at.Add(time.Hour), revokedAt.UTC(), "revoked once, at the first time")
	assert.Equal(t, member, revokedBy)

	// The hash still finds a revoked token: the service refuses it.
	g, err = d.byHash(t, tokenHash("first"))
	require.NoError(t, err)
	require.NotNil(t, g.RevokedAt)
}

func normalise(g store.AgentTokenGrant) store.AgentTokenGrant {
	g.ExpiresAt = g.ExpiresAt.UTC()
	return g
}

// The list keeps a token that stopped working for as long as asked: one
// revoked or expired at or after listedSince is listed, an older one is not.
func TestTheListOfTokensDropsLongEndedOnes(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "owner@example.com")
	active := d.addToken(t, member, tokenHash("active"), at.Add(30*24*time.Hour))
	expired := d.addToken(t, member, tokenHash("expired"), at) // expires at + 7 days
	revoked := d.addToken(t, member, tokenHash("revoked"), at.Add(20*24*time.Hour))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := NewAgentTokenRepository().Revoke(ctx, member, revoked.ID, at.Add(21*24*time.Hour))
		return err
	}))
	listed := func(since time.Time) []uuid.UUID {
		t.Helper()
		var ids []uuid.UUID
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			list, err := NewAgentTokenRepository().List(ctx, member, since, since, 100)
			for _, tok := range list {
				ids = append(ids, tok.ID)
			}
			return err
		}))
		return ids
	}
	assert.Equal(t, []uuid.UUID{active.ID, revoked.ID, expired.ID}, listed(at.Add(7*24*time.Hour)), "ended at the instant: still listed")
	assert.Equal(t, []uuid.UUID{active.ID, revoked.ID}, listed(at.Add(7*24*time.Hour+time.Second)))
	assert.Equal(t, []uuid.UUID{active.ID}, listed(at.Add(21*24*time.Hour+time.Second)), "a revoked token ends when it is revoked, whatever its expiry")
}

// The list shows the tokens that work first, the newest first, then the
// ended ones, the most recently ended first, and at most as many as asked;
// the count of recent creations includes revoked tokens.
func TestTheListOfTokensIsOrderedAndBounded(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "owner@example.com")
	now := at.Add(10 * 24 * time.Hour)
	// Created first, ended last: an old token revoked just now.
	oldRevoked := d.addTokenLasting(t, member, tokenHash("old revoked"), at, 30*24*time.Hour)
	// Still working, created on days 2 and 3.
	older := d.addTokenLasting(t, member, tokenHash("older"), at.Add(24*time.Hour), 30*24*time.Hour)
	newer := d.addTokenLasting(t, member, tokenHash("newer"), at.Add(2*24*time.Hour), 30*24*time.Hour)
	// Created last, ended on day 8: expired.
	expired := d.addTokenLasting(t, member, tokenHash("expired"), at.Add(7*24*time.Hour), 24*time.Hour)
	tokens := NewAgentTokenRepository()
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := tokens.Revoke(ctx, member, oldRevoked.ID, now.Add(-time.Hour))
		return err
	}))
	listed := func(limit int) []uuid.UUID {
		t.Helper()
		var ids []uuid.UUID
		require.NoError(t, d.in(t, func(ctx context.Context) error {
			list, err := tokens.List(ctx, member, now, now.Add(-30*24*time.Hour), limit)
			for _, tok := range list {
				ids = append(ids, tok.ID)
			}
			return err
		}))
		return ids
	}
	assert.Equal(t, []uuid.UUID{newer.ID, older.ID, oldRevoked.ID, expired.ID}, listed(100))
	assert.Equal(t, []uuid.UUID{newer.ID, older.ID, oldRevoked.ID}, listed(3), "the ended ones are cut first")
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		n, err := tokens.CountCreatedSince(ctx, member, at)
		require.NoError(t, err)
		assert.Equal(t, 4, n, "revoked and expired ones count")
		n, err = tokens.CountCreatedSince(ctx, member, at.Add(24*time.Hour+time.Second))
		require.NoError(t, err)
		assert.Equal(t, 2, n, "from the instant asked")
		return nil
	}))
}

// addTokenLasting is addToken with the lifetime given.
func (d testDB) addTokenLasting(t *testing.T, member uuid.UUID, hash []byte, created time.Time, lifetime time.Duration) store.NewAgentToken {
	t.Helper()
	tok := store.NewAgentToken{
		ID: newID(), MemberID: member, TokenHash: hash, Name: "t", Access: store.AgentAccessRead,
		Tools: []string{"get_now"}, CreatedAt: created, ExpiresAt: created.Add(lifetime),
	}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewAgentTokenRepository().Create(ctx, tok)
	}))
	return tok
}

// Two creations for one member take turns on the member's row: counted
// under the lock, the cap holds whatever the interleaving.
func TestTheTokenCapHoldsUnderConcurrency(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "owner@example.com")
	const limit, tries = 3, 8
	var wg sync.WaitGroup
	created := make(chan bool, tries)
	for i := range tries {
		wg.Go(func() {
			err := d.in(t, func(ctx context.Context) error {
				tokens := NewAgentTokenRepository()
				if err := NewMemberRepository().HoldExclusive(ctx, member); err != nil {
					return err
				}
				n, err := tokens.CountActive(ctx, member, at)
				if err != nil {
					return err
				}
				if n >= limit {
					created <- false
					return nil
				}
				created <- true
				return tokens.Create(ctx, store.NewAgentToken{
					ID: newID(), MemberID: member, TokenHash: tokenHash(string(rune('a' + i))), Name: "t", Access: store.AgentAccessRead,
					Tools: []string{"get_now"}, CreatedAt: at, ExpiresAt: at.Add(time.Hour),
				})
			})
			assert.NoError(t, err)
		})
	}
	wg.Wait()
	close(created)
	n := 0
	for ok := range created {
		if ok {
			n++
		}
	}
	assert.Equal(t, limit, n)
	assert.Equal(t, limit, count(t, t.Context(), d.owner, `SELECT count(*) FROM agent_tokens`))
}

func TestAgentTokenTableRules(t *testing.T) {
	d := newTestDB(t)
	ctx := t.Context()
	member := d.household(t, "a@example.com")
	insert := `INSERT INTO agent_tokens (id, member_id, token_hash, name, access, tools, created_at, expires_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`
	for name, args := range map[string][]any{
		"a short hash":                   {newID(), member, []byte("short"), "t", "read", []string{"get_now"}, at, at.Add(time.Hour)},
		"an empty name":                  {newID(), member, tokenHash("1"), "", "read", []string{"get_now"}, at, at.Add(time.Hour)},
		"a long name":                    {newID(), member, tokenHash("2"), strings.Repeat("a", 61), "read", []string{"get_now"}, at, at.Add(time.Hour)},
		"another access":                 {newID(), member, tokenHash("3"), "t", "admin", []string{"get_now"}, at, at.Add(time.Hour)},
		"no tools":                       {newID(), member, tokenHash("4"), "t", "read", []string{}, at, at.Add(time.Hour)},
		"an end before":                  {newID(), member, tokenHash("5"), "t", "read", []string{"get_now"}, at, at},
		"an infinite lifetime":           {newID(), member, tokenHash("6"), "t", "read", []string{"get_now"}, at, "infinity"},
		"over 365 days":                  {newID(), member, tokenHash("7"), "t", "read", []string{"get_now"}, at, at.Add(365*24*time.Hour + time.Second)},
		"a NULL tool":                    {newID(), member, tokenHash("8"), "t", "read", "{get_now,NULL}", at, at.Add(time.Hour)},
		"tools in two dims":              {newID(), member, tokenHash("9"), "t", "read", "{{get_now},{get_me}}", at, at.Add(time.Hour)},
		"an empty tool name":             {newID(), member, tokenHash("10"), "t", "read", []string{"get_now", ""}, at, at.Add(time.Hour)},
		"a long tool name":               {newID(), member, tokenHash("11"), "t", "read", []string{strings.Repeat("a", 65)}, at, at.Add(time.Hour)},
		"a tool name, spelled otherwise": {newID(), member, tokenHash("12"), "t", "read", []string{"Get-Now"}, at, at.Add(time.Hour)},
		"a comma in a tool":              {newID(), member, tokenHash("13"), "t", "read", []string{"get_now,get_me"}, at, at.Add(time.Hour)},
	} {
		_, err := d.owner.Exec(ctx, insert, args...)
		assert.Equal(t, "23514", pgCode(err), name)
	}
	tok := d.addToken(t, member, tokenHash("same"), at)
	_, err := d.owner.Exec(ctx, insert, newID(), member, tokenHash("same"), "t", "read", []string{"get_now"}, at, at.Add(time.Hour))
	assert.Equal(t, codeUniqueViolation, pgCode(err), "a token hash is unique")
	_, err = d.owner.Exec(ctx, `UPDATE agent_tokens SET revoked_by = $2 WHERE id = $1`, tok.ID, member)
	assert.Equal(t, "23514", pgCode(err), "revoked by someone, but not revoked")
	_, err = d.owner.Exec(ctx, insert, newID(), member, tokenHash("longest"), "t", "read", []string{strings.Repeat("a", 64)}, at, at.Add(365*24*time.Hour))
	require.NoError(t, err, "a 64-character tool name and a 365-day lifetime are allowed")
	for name, value := range map[string]string{
		"more than 200":     `array_fill('x'::text, ARRAY[201])`,
		"a NULL":            `'{get_now,NULL}'`,
		"two dimensions":    `'{{get_now},{get_me}}'`,
		"an empty name":     `'{""}'`,
		"another spelling":  `'{GET_NOW}'`,
		"a comma in a name": `'{"get_now,get_me"}'`,
	} {
		_, err = d.owner.Exec(ctx, `UPDATE household SET agent_disabled_tools = `+value)
		assert.Equal(t, "23514", pgCode(err), "switched-off tools: "+name)
	}
	_, err = d.owner.Exec(ctx, `UPDATE household SET agent_settings_version = -1`)
	assert.Equal(t, "23514", pgCode(err), "the version is never negative")

	// A revocation is final: neither the application role nor the
	// migrations' role can clear it, move it, or change who revoked it.
	third := d.addMember(t, "Lou", "violet")
	_, err = d.owner.Exec(ctx, `UPDATE agent_tokens SET revoked_at = $2, revoked_by = member_id WHERE id = $1`, tok.ID, at.Add(time.Minute))
	require.NoError(t, err)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		tx := txOf(ctx)
		for _, sql := range []string{
			`UPDATE agent_tokens SET revoked_at = NULL, revoked_by = NULL`,
			`UPDATE agent_tokens SET revoked_at = revoked_at + interval '1 hour'`,
			`UPDATE agent_tokens SET revoked_by = '` + third.String() + `'`,
			`UPDATE agent_tokens SET revoked_by = NULL, revoked_at = now()`,
		} {
			_, err := tx.Exec(ctx, "SAVEPOINT s")
			require.NoError(t, err)
			_, err = tx.Exec(ctx, sql)
			assert.Equal(t, "23514", pgCode(err), sql)
			_, err = tx.Exec(ctx, "ROLLBACK TO SAVEPOINT s")
			require.NoError(t, err)
		}
		return nil
	}))
	_, err = d.owner.Exec(ctx, `UPDATE agent_tokens SET revoked_at = NULL, revoked_by = NULL WHERE id = $1`, tok.ID)
	assert.Equal(t, "23514", pgCode(err), "a trigger raising check_violation, so not even the owner role can undo it")
	_, err = d.owner.Exec(ctx, `UPDATE agent_tokens SET revoked_by = $2 WHERE id = $1`, tok.ID, third)
	assert.Equal(t, "23514", pgCode(err), "who revoked it: the same trigger")

	// Removing the member ends their tokens. The ones they had revoked name
	// nobody any more.
	second := d.addMember(t, "Kim", "lime")
	kims := d.addToken(t, second, tokenHash("kim"), at)
	byKim := d.addToken(t, second, tokenHash("revoked by kim"), at)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		_, err := NewAgentTokenRepository().Revoke(ctx, second, byKim.ID, at.Add(time.Minute))
		require.NoError(t, err)
		return NewMemberRepository().Delete(ctx, second, member, at.Add(time.Hour))
	}))
	assert.Equal(t, 1, count(t, ctx, d.owner, `SELECT count(*) FROM agent_tokens WHERE id = $1 AND revoked_at = $2 AND revoked_by = $3`, kims.ID, at.Add(time.Hour), member))
	assert.Equal(t, 1, count(t, ctx, d.owner, `SELECT count(*) FROM agent_tokens WHERE id = $1 AND revoked_by IS NULL AND revoked_at = $2`, byKim.ID, at.Add(time.Minute)))
	assert.Equal(t, 1, count(t, ctx, d.owner, `SELECT count(*) FROM agent_tokens WHERE id = $1 AND revoked_by = $2`, tok.ID, member))
}

func TestTheHouseholdsLimitsOnAgents(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	households := NewHouseholdRepository()
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		st, err := households.GetAgentSettings(ctx)
		require.NoError(t, err)
		assert.Equal(t, store.AgentSettings{Enabled: true, DisabledTools: []string{}}, st, "on, nothing switched off, by default")

		off := false
		st, changed, err := households.UpdateAgentSettings(ctx, store.AgentSettingsChange{Enabled: &off})
		require.NoError(t, err)
		assert.True(t, changed)
		assert.Equal(t, store.AgentSettings{Enabled: false, DisabledTools: []string{}, Version: 1}, st)

		st, changed, err = households.UpdateAgentSettings(ctx, store.AgentSettingsChange{SwitchOff: []string{"delete_task", "create_place"}})
		require.NoError(t, err)
		assert.True(t, changed)
		assert.Equal(t, store.AgentSettings{Enabled: false, DisabledTools: []string{"create_place", "delete_task"}, Version: 2}, st,
			"a change keeps what it leaves out")

		st, changed, err = households.UpdateAgentSettings(ctx, store.AgentSettingsChange{SwitchOff: []string{"get_now"}, SwitchOn: []string{"delete_task", "list_tasks"}})
		require.NoError(t, err)
		assert.True(t, changed)
		assert.Equal(t, []string{"create_place", "get_now"}, st.DisabledTools, "only the tools named change")
		assert.Equal(t, int64(3), st.Version)

		// Nothing to change: no row is written, the version stays.
		st, changed, err = households.UpdateAgentSettings(ctx, store.AgentSettingsChange{
			Enabled: &off, SwitchOff: []string{"get_now"}, SwitchOn: []string{"delete_task"},
		})
		require.NoError(t, err)
		assert.False(t, changed)
		assert.Equal(t, store.AgentSettings{Enabled: false, DisabledTools: []string{"create_place", "get_now"}, Version: 3}, st)
		st, changed, err = households.UpdateAgentSettings(ctx, store.AgentSettingsChange{})
		require.NoError(t, err)
		assert.False(t, changed, "an empty change changes nothing")
		assert.Equal(t, int64(3), st.Version)
		return nil
	}))
}

// Two changes at the same moment to different tools both stick: the second
// waits for the first's row and is applied to its result, not to what it
// read before.
func TestChangesToTheLimitsAtOnceDoNotUndoEachOther(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	households := NewHouseholdRepository()
	firstWrote, finish := make(chan struct{}), make(chan struct{})
	first := make(chan error, 1)
	go func() {
		first <- d.in(t, func(ctx context.Context) error {
			_, _, err := households.UpdateAgentSettings(ctx, store.AgentSettingsChange{SwitchOff: []string{"delete_task"}})
			close(firstWrote)
			<-finish
			return err
		})
	}()
	<-firstWrote
	second := make(chan store.AgentSettings, 1)
	secondErr := make(chan error, 1)
	go func() {
		secondErr <- d.in(t, func(ctx context.Context) error {
			st, _, err := households.UpdateAgentSettings(ctx, store.AgentSettingsChange{SwitchOff: []string{"create_place"}, SwitchOn: []string{"get_now"}})
			second <- st
			return err
		})
	}()
	require.Eventually(t, func() bool { return lockWaiters(t, d) > 0 }, 5*time.Second, 5*time.Millisecond, "the second waits for the first's row")
	close(finish)
	require.NoError(t, <-first)
	require.NoError(t, <-secondErr)
	st := <-second
	assert.Equal(t, []string{"create_place", "delete_task"}, st.DisabledTools, "both tools are off")
	assert.Equal(t, int64(2), st.Version)
}
