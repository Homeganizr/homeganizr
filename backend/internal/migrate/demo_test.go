package migrate_test

import (
	"database/sql"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

const (
	notADemo         = "55000"
	lockNotAvailable = "55P03"
	eraseDemo        = `SELECT demo_erase_household()`
)

// tables are the app's tables with how many rows each has.
func tables(t *testing.T, db *sql.DB) map[string]int {
	t.Helper()
	counts := map[string]int{}
	for _, name := range rows(t, db, `SELECT relname FROM pg_class WHERE relnamespace = 'public'::regnamespace
		AND relkind IN ('r', 'p') AND relname NOT LIKE 'goose_db_version%'`) {
		var n int
		require.NoError(t, db.QueryRowContext(t.Context(), `SELECT count(*) FROM `+name).Scan(&n))
		counts[name] = n
	}
	return counts
}

// The household of a normal server is not erased, and cannot be made into one
// that is, even by the application role itself.
func TestOnlyTheHouseholdOfADemoIsErased(t *testing.T) {
	db, app := migrated(t)
	before := tables(t, db)
	refused(t, app, notADemo, "", eraseDemo)
	refused(t, app, checkViolation, "household_demo_marker_is_final", `UPDATE household SET demo_seeded_at = now()`)
	refused(t, db, checkViolation, "household_demo_marker_is_final", `UPDATE household SET demo_seeded_at = now()`)
	refused(t, app, notADemo, "", eraseDemo)
	assert.Equal(t, before, tables(t, db))

	exec(t, db, `DELETE FROM household`)
	refused(t, app, notADemo, "", eraseDemo) // members of no household are not a demo's
}

func TestErasingTheHouseholdOfADemoEmptiesEveryTable(t *testing.T) {
	ownerURL, appURL := testdb.Migrated(t)
	db, app := open(t, ownerURL), open(t, appURL)
	exec(t, app, eraseDemo) // nothing there yet: nothing to refuse
	exec(t, app, `INSERT INTO household (time_zone, created_at, roll_forward_at, demo_seeded_at) VALUES ('Europe/Paris', now(), now(), now())`)
	refused(t, app, checkViolation, "household_demo_marker_is_final", `UPDATE household SET demo_seeded_at = NULL`)
	// One row at least in each table, whatever the tables are: without the
	// checks and keys, which are not what this is about.
	exec(t, db, insertPlaces...)
	exec(t, db,
		`INSERT INTO picture_erasures (storage_key, due_at) VALUES (repeat('a', 32), 'infinity')`,
		`INSERT INTO pictures (id, place_id, storage_key, width, height, created_at) VALUES (gen_random_uuid(), '`+room+`', repeat('a', 32), 1, 1, now())`,
		`INSERT INTO picture_erasures (storage_key, due_at) VALUES (repeat('b', 32), 'infinity')`)
	exec(t, app, eraseDemo)
	for table, n := range tables(t, db) {
		if table != "picture_erasures" {
			assert.Zero(t, n, table)
		}
	}
	assert.Equal(t, []string{"a -infinity", "b infinity"},
		rows(t, db, `SELECT left(storage_key, 1) || ' ' || due_at FROM picture_erasures ORDER BY storage_key`), "the files are left to be erased")
	def := rows(t, db, `SELECT pg_get_functiondef('demo_erase_household'::regproc)`)[0]
	for table := range tables(t, db) {
		assert.Contains(t, def, "public."+table, "a new table must be erased too: replace the function in the migration that adds it")
	}
	assert.Equal(t, []string{"f"}, rows(t, db, `SELECT CASE WHEN has_function_privilege('public', 'demo_erase_household()', 'EXECUTE') THEN 't' ELSE 'f' END`))
}

// A change in progress is waited for, and what never ends is given up on.
func TestErasingADemoWaitsAShortTime(t *testing.T) {
	ownerURL, appURL := testdb.Migrated(t)
	db, app := open(t, ownerURL), open(t, appURL)
	exec(t, app, `INSERT INTO household (time_zone, created_at, roll_forward_at, demo_seeded_at) VALUES ('Europe/Paris', now(), now(), now())`)
	tx, err := db.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	_, err = tx.ExecContext(t.Context(), `SELECT * FROM members FOR SHARE`)
	require.NoError(t, err)

	start := time.Now()
	refused(t, app, lockNotAvailable, "", eraseDemo)
	assert.Less(t, time.Since(start), 9*time.Second)

	erased := make(chan error, 1)
	go func() { _, err := app.ExecContext(t.Context(), eraseDemo); erased <- err }()
	time.Sleep(500 * time.Millisecond) // long enough for one try to fail
	// Between two tries the change can go on to the household itself.
	_, err = tx.ExecContext(t.Context(), `SELECT * FROM household FOR SHARE`)
	require.NoError(t, err)
	require.NoError(t, tx.Commit())
	require.NoError(t, <-erased)
}
