package migrate_test

import (
	"database/sql"
	"io/fs"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/pressly/goose/v3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/db"
	"github.com/homeganizr/homeganizr/backend/internal/migrate"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// erasing is how many migrations come before the one that erases the members
// removed earlier.
func erasing() int {
	return slices.IndexFunc(migrations, func(name string) bool { return strings.HasSuffix(name, "_erase_removed_members.sql") })
}

// beforeErasing is a database with every migration before the one that erases
// the members removed earlier, and a household whose owner is Sam.
func beforeErasing(t *testing.T) (url string, conn *sql.DB) {
	t.Helper()
	files := fstest.MapFS{}
	for _, name := range migrations[:erasing()] {
		data, err := fs.ReadFile(db.Migrations, "migrations/"+name)
		require.NoError(t, err)
		files[name] = &fstest.MapFile{Data: data}
	}
	url = testdb.New(t)
	testdb.AppURL(t, url)
	conn = open(t, url)
	conn.SetMaxOpenConns(1)
	_, err := conn.ExecContext(t.Context(), `SELECT set_config($1, $2, false)`, migrate.AppRoleSetting, testdb.AppRole())
	require.NoError(t, err)
	provider, err := goose.NewProvider(goose.DialectPostgres, conn, files)
	require.NoError(t, err)
	_, err = provider.Up(t.Context())
	require.NoError(t, err)
	exec(t, conn, insertHousehold, insertMember(owner, "Sam", "magenta"), insertCredential(owner, "sam@example.com"),
		insertDevice(owner), insertToken(owner, "House agent"))
	return url, conn
}

func insertMember(id, name, colour string) string {
	return `INSERT INTO members (id, name, colour, language, time_format, owner, created_at, updated_at)
		VALUES ('` + id + `', '` + name + `', '` + colour + `', 'fr', 'h24', '` + id + `' = '` + owner + `', now(), now())`
}

func insertCredential(id, email string) string {
	return `INSERT INTO credentials (member_id, email, password_hash, created_at, updated_at) VALUES ('` + id + `', '` + email + `', '$argon2id$x', now(), now())`
}

func insertDevice(member string) string {
	return `INSERT INTO devices (id, member_id, marker_hash, browser, system, created_at, last_used_at)
		VALUES (gen_random_uuid(), '` + member + `', sha256('` + member + `'), 'firefox', 'linux', now(), now())`
}

func insertToken(member, name string) string {
	return `INSERT INTO agent_tokens (id, member_id, token_hash, name, access, tools, created_at, expires_at)
		VALUES (gen_random_uuid(), '` + member + `', sha256('` + member + `'), '` + name + `', 'read', '{get_now}', now(), now() + interval '30 days')`
}

// insertInvite is an invite sent so many days ago.
func insertInvite(email, name, daysAgo string) string {
	sent := `now() - interval '` + daysAgo + ` days'`
	return `INSERT INTO invites (id, token_hash, email, name, created_at, sent_at, expires_at)
		VALUES (gen_random_uuid(), sha256('` + email + daysAgo + `'), '` + email + `', '` + name + `', ` + sent + `, ` + sent + `, now() + interval '1 day')`
}

// holding are the tables with a row that holds the text, whatever its case.
func holding(t *testing.T, db *sql.DB, text string) []string {
	t.Helper()
	var found []string
	for table := range tables(t, db) {
		var n int
		require.NoError(t, db.QueryRowContext(t.Context(), `SELECT count(*) FROM `+table+` r WHERE strpos(lower(to_jsonb(r)::text), lower($1)) > 0`, text).Scan(&n))
		if n > 0 {
			found = append(found, table)
		}
	}
	return found
}

// Kim was removed two days ago, as earlier versions did it, and Zoe deleted
// their account. The upgrade erases both, and nobody else.
func TestTheUpgradeErasesTheMembersRemovedBefore(t *testing.T) {
	const kim, zoe = bins, plants
	url, conn := beforeErasing(t)
	retire := func(id, by string) []string {
		return []string{
			`UPDATE credentials SET retired_at = now() - interval '2 days', password_hash = NULL WHERE member_id = '` + id + `'`,
			`UPDATE devices SET removed_at = now(), removed_by = '` + by + `', marker_hash = NULL WHERE member_id = '` + id + `'`,
			`UPDATE agent_tokens SET revoked_at = now(), revoked_by = NULL WHERE member_id = '` + id + `'`,
			`UPDATE members SET deleted_at = now() - interval '2 days', deleted_by = '` + by + `' WHERE id = '` + id + `'`,
		}
	}
	exec(t, conn, insertMember(kim, "Kim", "lime"), insertCredential(kim, "kim@example.com"), insertDevice(kim), insertToken(kim, "Kim laptop"))
	exec(t, conn, retire(kim, owner)...)
	exec(t, conn, insertMember(zoe, "Zoe", "lime"), insertCredential(zoe, "zoe@example.com"), insertDevice(zoe), insertToken(zoe, "Zoe laptop"))
	exec(t, conn, retire(zoe, zoe)...)
	exec(t, conn,
		// An address Kim had before they changed it: only the name says so.
		insertInvite("before@example.com", "Kim", "9"),
		`UPDATE invites SET deleted_at = now(), deleted_by = '`+owner+`'`,
		insertInvite("kim@example.com", "Kim", "5"),
		// Sent since: the owner wants this person back.
		insertInvite("zoe@example.com", "Zoe again", "1"),
		insertInvite("max@example.com", "Max", "5"))
	change := func(member, email, asked string) string {
		return `INSERT INTO email_changes (member_id, token_hash, email, created_at, expires_at) VALUES ('` + member + `', sha256('` + email + `'), '` + email + `',
			now() - interval '` + asked + ` days', now() - interval '` + asked + ` days' + interval '1 day')`
	}
	exec(t, conn, insertMember(filter, "Max", "sky"), change(owner, "kim@example.com", "3"), change(filter, "zoe@example.com", "0"))
	sams := rows(t, conn, `SELECT to_jsonb(m)::text FROM members m WHERE owner`)

	run(t, url, migrate.Up)

	for _, text := range []string{"kim", "before@example.com", "Zoe laptop"} {
		assert.Empty(t, holding(t, conn, text), text)
	}
	assert.ElementsMatch(t, []string{"invites", "email_changes"}, holding(t, conn, "zoe"), "asked for since")
	assert.Equal(t, []string{"max@example.com", "zoe@example.com"}, rows(t, conn, `SELECT email FROM invites ORDER BY email`))
	assert.Equal(t, []string{"en", "en"}, rows(t, conn, `SELECT concat(name, language, time_format) FROM members WHERE deleted_at IS NOT NULL`))
	assert.Equal(t, sams, rows(t, conn, `SELECT to_jsonb(m)::text FROM members m WHERE owner`))
	for _, table := range []string{"credentials", "devices", "agent_tokens"} {
		assert.Equal(t, []string{owner}, rows(t, conn, `SELECT member_id FROM `+table), table)
	}

	// The database holds to it, whatever the app does.
	refused(t, conn, checkViolation, "members_name_check", `UPDATE members SET name = 'Kim' WHERE id = '`+kim+`'`)
	refused(t, conn, checkViolation, "members_name_check", `UPDATE members SET name = '' WHERE owner`)

	for range len(migrations) - erasing() {
		run(t, url, migrate.Down)
	}
	assert.Equal(t, []string{"Former member", "Former member"}, rows(t, conn, `SELECT name FROM members WHERE deleted_at IS NOT NULL`))
	run(t, url, migrate.Up)
}

// Without a removed member, a withdrawn invite stays as it was.
func TestTheUpgradeOfAHouseholdNobodyLeftErasesNothing(t *testing.T) {
	url, conn := beforeErasing(t)
	exec(t, conn, insertInvite("max@example.com", "Max", "5"), `UPDATE invites SET deleted_at = now(), deleted_by = '`+owner+`'`)
	before := tables(t, conn)
	run(t, url, migrate.Up)
	assert.Subset(t, tables(t, conn), before)
}
