package migrate_test

import (
	"database/sql"
	"io/fs"
	"os"
	"regexp"
	"slices"
	"testing"
	"testing/fstest"

	"github.com/pressly/goose/v3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/db"
	"github.com/homeganizr/homeganizr/backend/internal/migrate"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// schemaQuery is one line for each thing the schema holds: relations, columns
// in their order, constraints, indexes, triggers, functions, types and every
// right, each with its owner where it has one. goose's own table is left out.
const schemaQuery = `
WITH relations AS (
	SELECT c.* FROM pg_class c
	WHERE c.relnamespace = 'public'::regnamespace AND c.relname NOT LIKE 'goose_db_version%'
), functions AS (
	SELECT * FROM pg_proc WHERE pronamespace = 'public'::regnamespace
)
SELECT format('relation %s kind=%s owner=%s persistence=%s rls=%s/%s options=%s',
	relname, relkind, relowner::regrole, relpersistence, relrowsecurity, relforcerowsecurity, reloptions) AS line FROM relations
UNION ALL
SELECT format('column %s.%s %s %s notnull=%s default=%s identity=%s generated=%s collation=%s', r.relname, a.attnum, a.attname,
	format_type(a.atttypid, a.atttypmod), a.attnotnull, pg_get_expr(d.adbin, d.adrelid), a.attidentity, a.attgenerated, a.attcollation::regcollation)
	FROM relations r JOIN pg_attribute a ON a.attrelid = r.oid AND a.attnum > 0 AND NOT a.attisdropped
	LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
UNION ALL
SELECT format('constraint %s.%s %s validated=%s', r.relname, k.conname, pg_get_constraintdef(k.oid), k.convalidated)
	FROM relations r JOIN pg_constraint k ON k.conrelid = r.oid
UNION ALL
SELECT format('index %s valid=%s ready=%s', pg_get_indexdef(i.indexrelid), i.indisvalid, i.indisready)
	FROM relations r JOIN pg_index i ON i.indrelid = r.oid
UNION ALL
SELECT format('trigger %s enabled=%s', pg_get_triggerdef(t.oid), t.tgenabled)
	FROM relations r JOIN pg_trigger t ON t.tgrelid = r.oid WHERE NOT t.tgisinternal
UNION ALL
SELECT format('function %s owner=%s', pg_get_functiondef(oid), proowner::regrole) FROM functions WHERE prokind <> 'a'
UNION ALL
SELECT format('type %s kind=%s owner=%s', typname, typtype, typowner::regrole)
	FROM pg_type WHERE typnamespace = 'public'::regnamespace AND typname NOT LIKE '%goose_db_version%'
UNION ALL
SELECT format('right %s %s to=%s grantable=%s', g.what, a.privilege_type,
	CASE a.grantee WHEN 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.is_grantable)
	FROM (
		SELECT 'relation ' || relname AS what, coalesce(relacl, acldefault(CASE relkind WHEN 'S' THEN 's' ELSE 'r' END::"char", relowner)) AS acl
			FROM relations WHERE relkind IN ('r', 'p', 'v', 'm', 'S')
		UNION ALL SELECT format('column %s.%s', r.relname, a.attname), a.attacl
			FROM relations r JOIN pg_attribute a ON a.attrelid = r.oid WHERE a.attacl IS NOT NULL
		UNION ALL SELECT 'function ' || oid::regprocedure, coalesce(proacl, acldefault('f', proowner)) FROM functions
		UNION ALL SELECT 'schema public', nspacl FROM pg_namespace WHERE nspname = 'public'
	) g CROSS JOIN LATERAL aclexplode(g.acl) a
ORDER BY line`

func schemaOf(t *testing.T, db *sql.DB) []string {
	t.Helper()
	rows, err := db.QueryContext(t.Context(), schemaQuery)
	require.NoError(t, err)
	defer func() { _ = rows.Close() }()
	var lines []string
	for rows.Next() {
		var line string
		require.NoError(t, rows.Scan(&line))
		lines = append(lines, line)
	}
	require.NoError(t, rows.Err())
	return lines
}

const (
	atRoom  = "0193a000-0000-7000-8000-000000000008"
	atShelf = "0193a000-0000-7000-8000-000000000009"
	gone    = "0193a000-0000-7000-8000-00000000000a"
)

// released migrates a new database with the migration files that an earlier
// release had, and fills it with a household, an item and tasks with and
// without a place, one of them deleted.
func released(t *testing.T, files fstest.MapFS) (url string, db *sql.DB) {
	t.Helper()
	url = testdb.New(t)
	testdb.AppURL(t, url)
	db = open(t, url)
	// One connection, so that goose migrates on the one that has the setting.
	db.SetMaxOpenConns(1)
	_, err := db.ExecContext(t.Context(), `SELECT set_config($1, $2, false)`, migrate.AppRoleSetting, testdb.AppRole())
	require.NoError(t, err)
	provider, err := goose.NewProvider(goose.DialectPostgres, db, files)
	require.NoError(t, err)
	_, err = provider.Up(t.Context())
	require.NoError(t, err)

	task := func(id, title, place string) string {
		return `INSERT INTO tasks (id, title, schedule_kind, one_off_mode, one_off_date, place_id, created_at, updated_at)
			VALUES ('` + id + `', '` + title + `', 'one_off', 'scheduled_day', '2026-12-09', ` + place + `, now(), now())`
	}
	exec(t, db, insertHousehold,
		`INSERT INTO members (id, name, colour, language, owner, created_at, updated_at) VALUES ('`+owner+`', 'Sam', 'magenta', 'en', true, now(), now())`)
	exec(t, db, insertPlaces...)
	exec(t, db,
		`INSERT INTO items (id, place_id, name, name_key, created_at, updated_at) VALUES ('`+filter+`', '`+home+`', 'Filter', 'filter', now(), now())`,
		task(bins, "Bins", "NULL"),
		task(atRoom, "In the room", "'"+room+"'"),
		task(atShelf, "On the shelf", "'"+shelf+"'"),
		task(gone, "Gone", "'"+room+"'"),
		`UPDATE tasks SET deleted_at = now(), deleted_by = '`+owner+`' WHERE id = '`+gone+`'`)
	return url, db
}

// rows reads each row as one line of text.
func rows(t *testing.T, db *sql.DB, query string) []string {
	t.Helper()
	found, err := db.QueryContext(t.Context(), query)
	require.NoError(t, err)
	defer func() { _ = found.Close() }()
	var lines []string
	for found.Next() {
		var line string
		require.NoError(t, found.Scan(&line))
		lines = append(lines, line)
	}
	require.NoError(t, found.Err())
	return lines
}

var columnNumber = regexp.MustCompile(`^(column \w+)\.\d+`)

// unnumbered is the schema without the columns' numbers: a column that a
// Down adds again goes to the end of its table.
func unnumbered(schema []string) []string {
	out := make([]string, len(schema))
	for i, line := range schema {
		out[i] = columnNumber.ReplaceAllString(line, "$1")
	}
	slices.Sort(out)
	return out
}

const (
	linkBins = `INSERT INTO task_items (id, task_id, item_id, created_at) VALUES ('` + plants + `', '` + bins + `', '` + filter + `', now())`
	// The links to places, each as "task place position" and, when marked, by whom.
	placeLinks = `SELECT concat_ws(' ', t.title, p.name, l.position, CASE WHEN l.deleted_at IS NOT NULL THEN 'deleted by ' || m.name END)
		FROM task_places l JOIN tasks t ON t.id = l.task_id JOIN places p ON p.id = l.place_id
		LEFT JOIN members m ON m.id = l.deleted_by ORDER BY t.title, l.position`
	taskPlaces = `SELECT concat_ws(' ', t.title, coalesce(p.name, '-')) FROM tasks t LEFT JOIN places p ON p.id = t.place_id ORDER BY t.title`
)

// A database migrated by an earlier release ends with the schema a new one
// gets, its rows kept, and the app can use what is new in it. Going back takes
// the connections of assistants away, undoes the rules on removed members, takes
// two-step sign-in, the demo and the changes of email away, then the steps, and another gives each task the first of its
// places again.
func TestADatabaseOfAnEarlierReleaseUpgradesToTheSchemaOfANewOne(t *testing.T) {
	file := func(name string) *fstest.MapFile {
		data, err := fs.ReadFile(db.Migrations, "migrations/"+name)
		require.NoError(t, err)
		return &fstest.MapFile{Data: data}
	}
	// Release 0.0.2 had the tables of the second migration in its first one,
	// also under version 1. This is that file.
	second, err := os.ReadFile("testdata/schema_0.0.2.sql")
	require.NoError(t, err)
	ownerURL, _ := testdb.Migrated(t)
	want := schemaOf(t, open(t, ownerURL))
	for _, kind := range []string{"relation", "column", "constraint", "index", "trigger", "function", "type", "right"} {
		assert.Condition(t, func() bool {
			for _, line := range want {
				if len(line) > len(kind) && line[:len(kind)+1] == kind+" " {
					return true
				}
			}
			return false
		}, "the comparison sees no %s", kind)
	}

	for _, c := range []struct {
		release string
		files   fstest.MapFS
		linked  bool // the release could already link an item to a task
	}{
		{"0.0.1", fstest.MapFS{"00001_schema.sql": file("00001_schema.sql")}, false},
		{"0.0.2", fstest.MapFS{"00001_schema.sql": {Data: second}}, true},
		{"0.0.6", fstest.MapFS{"00001_schema.sql": file("00001_schema.sql"), "00002_task_items.sql": file("00002_task_items.sql")}, true},
	} {
		t.Run(c.release, func(t *testing.T) {
			url, db := released(t, c.files)
			var hasTable bool
			require.NoError(t, db.QueryRowContext(t.Context(), `SELECT to_regclass('task_items') IS NOT NULL`).Scan(&hasTable))
			require.Equal(t, c.linked, hasTable, "the starting state")
			if c.linked {
				exec(t, db, linkBins)
			}
			before := schemaOf(t, db)
			placed := rows(t, db, taskPlaces)

			applied := run(t, url, migrate.Up).Find("migration applied")
			require.Len(t, applied, len(migrations)-len(c.files))
			assert.Equal(t, want, schemaOf(t, db))
			assert.Equal(t, []string{"Gone Room 0 deleted by Sam", "In the room Room 0", "On the shelf Shelf 0"}, rows(t, db, placeLinks))

			app := open(t, testdb.AppURL(t, url))
			if !c.linked {
				exec(t, app, linkBins)
			}
			var links int
			require.NoError(t, app.QueryRowContext(t.Context(), `SELECT count(*) FROM task_items l
				JOIN tasks t ON t.id = l.task_id JOIN items i ON i.id = l.item_id WHERE t.title = 'Bins' AND i.name = 'Filter'`).Scan(&links))
			assert.Equal(t, 1, links)

			// A step can be written and ticked for an open occurrence.
			exec(t, app,
				`INSERT INTO occurrences (id, task_id, state, due, created_at) VALUES ('`+room+`', '`+bins+`', 'open', '2026-12-09', now())`,
				`INSERT INTO task_steps (id, task_id, text, position, created_at) VALUES ('`+shelf+`', '`+bins+`', 'Lid', 0, now())`,
				`INSERT INTO step_ticks (occurrence_id, step_id, task_id, created_at) VALUES ('`+room+`', '`+shelf+`', '`+bins+`', now())`)

			// The shelf now comes before the room.
			exec(t, app,
				`UPDATE task_places SET position = 1 WHERE task_id = '`+atRoom+`'`,
				`INSERT INTO task_places (id, task_id, place_id, position, created_at) VALUES (gen_random_uuid(), '`+atRoom+`', '`+shelf+`', 0, now())`)
			for range 5 {
				run(t, url, migrate.Down)
			}
			assert.Equal(t, []string{"t"}, rows(t, db, `SELECT CASE WHEN to_regclass('email_changes') IS NULL THEN 't' ELSE 'f' END`))
			run(t, url, migrate.Down)
			assert.Equal(t, []string{"gone"}, rows(t, db, `SELECT CASE WHEN to_regclass('task_steps') IS NULL AND to_regclass('step_ticks') IS NULL
				AND NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname IN ('task_steps_of_a_current_task', 'step_ticks_on_an_open_occurrence'))
				THEN 'gone' ELSE 'left' END`))
			run(t, url, migrate.Down)
			// The deleted task comes back with the place that it was at.
			placed = slices.Replace(placed, 2, 3, "In the room Shelf")
			assert.Equal(t, placed, rows(t, db, taskPlaces))
			if c.linked {
				assert.Equal(t, unnumbered(before), unnumbered(schemaOf(t, db)))
			}

			run(t, url, migrate.DownAll)
			run(t, url, migrate.CheckEmpty)
		})
	}
}

// The latest release had none of the migrations for a demo server, for two-step
// sign-in, for erasing removed members and for the connections of assistants. An
// upgrade keeps its members, how they sign in and their tokens, nobody has
// two-step sign-in on or an assistant connected, its household is not a demo's,
// and as many steps back is that release's schema again.
func TestADatabaseOfTheLatestReleaseUpgrades(t *testing.T) {
	const released = 5 // the migrations of the latest release
	files := fstest.MapFS{}
	for _, name := range migrations[:released] {
		data, err := fs.ReadFile(db.Migrations, "migrations/"+name)
		require.NoError(t, err)
		files[name] = &fstest.MapFile{Data: data}
	}
	ownerURL, _ := testdb.Migrated(t)
	want := schemaOf(t, open(t, ownerURL))

	url := testdb.New(t)
	testdb.AppURL(t, url)
	conn := open(t, url)
	conn.SetMaxOpenConns(1)
	_, err := conn.ExecContext(t.Context(), `SELECT set_config($1, $2, false)`, migrate.AppRoleSetting, testdb.AppRole())
	require.NoError(t, err)
	provider, err := goose.NewProvider(goose.DialectPostgres, conn, files)
	require.NoError(t, err)
	_, err = provider.Up(t.Context())
	require.NoError(t, err)
	exec(t, conn, insertHousehold,
		`INSERT INTO members (id, name, colour, language, owner, created_at, updated_at) VALUES ('`+owner+`', 'Sam', 'magenta', 'en', true, now(), now())`,
		`INSERT INTO credentials (member_id, email, password_hash, created_at, updated_at) VALUES ('`+owner+`', 'sam@example.com', '$argon2id$x', now(), now())`,
		`INSERT INTO agent_tokens (id, member_id, token_hash, name, access, tools, created_at, expires_at)
			VALUES ('`+bins+`', '`+owner+`', sha256('x'), 'Bot', 'read', '{get_now}', now(), now() + interval '30 days')`)
	before := schemaOf(t, conn)
	kept := `SELECT concat_ws(' ', m.name, c.email, c.password_hash, a.name, a.token_hash, a.revoked_at)
		FROM members m JOIN credentials c ON c.member_id = m.id JOIN agent_tokens a ON a.member_id = m.id`
	members := rows(t, conn, kept)
	require.Len(t, members, 1)

	require.Len(t, run(t, url, migrate.Up).Find("migration applied"), len(migrations)-released)
	assert.Equal(t, want, schemaOf(t, conn))
	assert.Equal(t, members, rows(t, conn, kept))
	app := open(t, testdb.AppURL(t, url))
	assert.Equal(t, []string{"0"}, rows(t, app, `SELECT count(*) FROM two_step`), "nobody has it on")
	assert.Equal(t, []string{"0"}, rows(t, app, `SELECT count(*) FROM oauth_connections`), "nobody has one")
	refused(t, app, notADemo, "", eraseDemo)
	refused(t, app, checkViolation, "household_demo_marker_is_final", `UPDATE household SET demo_seeded_at = now()`)
	assert.Equal(t, members, rows(t, conn, kept))

	for range len(migrations) - released {
		run(t, url, migrate.Down)
	}
	assert.Equal(t, unnumbered(before), unnumbered(schemaOf(t, conn)))
	assert.Equal(t, members, rows(t, conn, kept))
}
