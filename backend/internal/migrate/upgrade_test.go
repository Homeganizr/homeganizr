package migrate_test

import (
	"database/sql"
	"io/fs"
	"os"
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

// released migrates a new database with the one migration file that an
// earlier release had, and fills it with a household, a task and an item.
func released(t *testing.T, schema []byte) (url string, db *sql.DB) {
	t.Helper()
	url = testdb.New(t)
	testdb.AppURL(t, url)
	db = open(t, url)
	// One connection, so that goose migrates on the one that has the setting.
	db.SetMaxOpenConns(1)
	_, err := db.ExecContext(t.Context(), `SELECT set_config($1, $2, false)`, migrate.AppRoleSetting, testdb.AppRole())
	require.NoError(t, err)
	provider, err := goose.NewProvider(goose.DialectPostgres, db, fstest.MapFS{"00001_schema.sql": {Data: schema}})
	require.NoError(t, err)
	_, err = provider.Up(t.Context())
	require.NoError(t, err)

	exec(t, db, insertHousehold,
		`INSERT INTO members (id, name, colour, language, owner, created_at, updated_at) VALUES ('`+owner+`', 'Sam', 'magenta', 'en', true, now(), now())`,
		`INSERT INTO places (id, name, name_key, position, created_at, updated_at) VALUES ('`+owner+`', 'Home', 'home', 0, now(), now())`,
		`INSERT INTO items (id, place_id, name, name_key, created_at, updated_at) VALUES ('`+filter+`', '`+owner+`', 'Filter', 'filter', now(), now())`,
		`INSERT INTO tasks (id, title, schedule_kind, one_off_mode, one_off_date, created_at, updated_at)
		 VALUES ('`+bins+`', 'Bins', 'one_off', 'scheduled_day', '2026-12-09', now(), now())`)
	return url, db
}

const linkBins = `INSERT INTO task_items (id, task_id, item_id, created_at) VALUES ('` + plants + `', '` + bins + `', '` + filter + `', now())`

// A database migrated by an earlier release ends with the schema a new one
// gets, its rows kept, and the app can use what is new in it.
func TestADatabaseOfAnEarlierReleaseUpgradesToTheSchemaOfANewOne(t *testing.T) {
	first, err := fs.ReadFile(db.Migrations, "migrations/00001_schema.sql")
	require.NoError(t, err)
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
		schema  []byte
		linked  bool // the release could already link an item to a task
	}{{"0.0.1", first, false}, {"0.0.2", second, true}} {
		t.Run(c.release, func(t *testing.T) {
			url, db := released(t, c.schema)
			var hasTable bool
			require.NoError(t, db.QueryRowContext(t.Context(), `SELECT to_regclass('task_items') IS NOT NULL`).Scan(&hasTable))
			require.Equal(t, c.linked, hasTable, "the starting state")
			if c.linked {
				exec(t, db, linkBins)
			}

			applied := run(t, url, migrate.Up).Find("migration applied")
			require.Len(t, applied, len(migrations)-1)
			assert.Equal(t, want, schemaOf(t, db))

			app := open(t, testdb.AppURL(t, url))
			if !c.linked {
				exec(t, app, linkBins)
			}
			var links int
			require.NoError(t, app.QueryRowContext(t.Context(), `SELECT count(*) FROM task_items l
				JOIN tasks t ON t.id = l.task_id JOIN items i ON i.id = l.item_id WHERE t.title = 'Bins' AND i.name = 'Filter'`).Scan(&links))
			assert.Equal(t, 1, links)

			run(t, url, migrate.DownAll)
			run(t, url, migrate.CheckEmpty)
		})
	}
}
