package migrate_test

import (
	"database/sql"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/migrate"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

func open(t *testing.T, url string) *sql.DB {
	t.Helper()
	db, err := migrate.OpenDB(url, migrate.LockTimeout)
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })
	return db
}

func exec(t *testing.T, db *sql.DB, statements ...string) {
	t.Helper()
	for _, statement := range statements {
		_, err := db.ExecContext(t.Context(), statement)
		require.NoError(t, err, statement)
	}
}

// refused runs a statement that must fail with the SQLSTATE, on the
// constraint when one is named.
func refused(t *testing.T, db *sql.DB, code, constraint, statement string) {
	t.Helper()
	_, err := db.ExecContext(t.Context(), statement)
	var pgErr *pgconn.PgError
	require.ErrorAs(t, err, &pgErr, statement)
	assert.Equal(t, code, pgErr.Code, statement)
	assert.Equal(t, constraint, pgErr.ConstraintName, statement)
}

const (
	insufficientPrivilege = "42501"
	checkViolation        = "23514"
	uniqueViolation       = "23505"
	foreignKeyViolation   = "23503"

	owner  = "0193a000-0000-7000-8000-000000000001"
	bins   = "0193a000-0000-7000-8000-000000000002"
	plants = "0193a000-0000-7000-8000-000000000003"
	filter = "0193a000-0000-7000-8000-000000000004"

	home  = "0193a000-0000-7000-8000-000000000005"
	room  = "0193a000-0000-7000-8000-000000000006"
	shelf = "0193a000-0000-7000-8000-000000000007"

	insertHousehold = `INSERT INTO household (time_zone, created_at, roll_forward_at) VALUES ('Europe/Paris', now(), now())`
)

// insertPlaces adds Home, a room in it and a shelf in the room.
var insertPlaces = []string{
	`INSERT INTO places (id, name, name_key, position, created_at, updated_at) VALUES ('` + home + `', 'Home', 'home', 0, now(), now())`,
	`INSERT INTO places (id, parent_id, name, name_key, position, created_at, updated_at) VALUES ('` + room + `', '` + home + `', 'Room', 'room', 0, now(), now())`,
	`INSERT INTO places (id, parent_id, name, name_key, position, created_at, updated_at) VALUES ('` + shelf + `', '` + room + `', 'Shelf', 'shelf', 0, now(), now())`,
}

func migrated(t *testing.T) (ownerDB, appDB *sql.DB) {
	t.Helper()
	ownerURL, appURL := testdb.Migrated(t)
	ownerDB, appDB = open(t, ownerURL), open(t, appURL)
	exec(t, ownerDB, insertHousehold,
		`INSERT INTO members (id, name, colour, language, owner, created_at, updated_at) VALUES ('`+owner+`', 'Sam', 'magenta', 'en', true, now(), now())`,
		`INSERT INTO tasks (id, title, schedule_kind, one_off_mode, one_off_date, created_at, updated_at)
		 VALUES ('`+bins+`', 'Bins', 'one_off', 'scheduled_day', '2026-12-09', now(), now())`,
		`INSERT INTO tasks (id, title, schedule_kind, after_completion_every, after_completion_unit, after_completion_first_due, created_at, updated_at)
		 VALUES ('`+plants+`', 'Water the plants', 'after_completion', 1, 'weeks', '2026-12-06', now(), now())`)
	return ownerDB, appDB
}

// What a member deletes is only marked: the application role cannot delete the
// rows, nor change the schema that holds them to that.
func TestTheApplicationRoleCannotDeleteWhatIsKeptNorChangeTheSchema(t *testing.T) {
	_, app := migrated(t)
	for _, table := range []string{"household", "members", "credentials", "agent_tokens", "places", "items", "tasks", "task_items", "task_places"} {
		refused(t, app, insufficientPrivilege, "", "DELETE FROM "+table)
	}
	for _, table := range []string{"devices", "sessions", "password_resets", "invites", "occurrences", "pictures", "picture_erasures"} {
		exec(t, app, "DELETE FROM "+table)
	}
	refused(t, app, insufficientPrivilege, "", "UPDATE pictures SET width = 1")
	for _, statement := range []string{
		"TRUNCATE tasks CASCADE",
		"CREATE TABLE planted (id int)",
		"CREATE SCHEMA planted",
		"CREATE FUNCTION planted() RETURNS int LANGUAGE sql AS 'SELECT 1'",
		"CREATE TRIGGER planted BEFORE UPDATE ON tasks FOR EACH ROW EXECUTE FUNCTION members_add_version()",
		"ALTER TABLE tasks ADD COLUMN planted text",
		"ALTER TABLE tasks DISABLE TRIGGER ALL",
		"ALTER FUNCTION require_live_member() RENAME TO planted",
		"DROP TABLE tasks CASCADE",
		"SELECT * FROM goose_db_version",
	} {
		refused(t, app, insufficientPrivilege, "", statement)
	}
}

func TestTheDatabaseHoldsOneHousehold(t *testing.T) {
	db, _ := migrated(t)
	refused(t, db, uniqueViolation, "household_pkey", insertHousehold)
	refused(t, db, checkViolation, "household_only_one_check", `UPDATE household SET only_one = false`)
}

func TestATaskIsHeldToItsForm(t *testing.T) {
	db, _ := migrated(t)
	for _, c := range []struct{ constraint, statement string }{
		{"tasks_time_of_day_minute", `UPDATE tasks SET time_of_day = '08:30:15' WHERE id = '` + bins + `'`},
		{"tasks_time_of_day_minute", `UPDATE tasks SET time_of_day = '08:30:00.5' WHERE id = '` + bins + `'`},
		{"tasks_time_of_day_minute", `UPDATE tasks SET time_of_day = '24:00' WHERE id = '` + bins + `'`},
		{"tasks_undated_one_off", `UPDATE tasks SET time_of_day = '08:30', one_off_mode = 'no_date', one_off_date = NULL WHERE id = '` + bins + `'`},
		{"tasks_paused_repeating", `UPDATE tasks SET paused_at = now() WHERE id = '` + bins + `'`},
		{"tasks_paused_at_check", `UPDATE tasks SET paused_at = 'infinity' WHERE id = '` + plants + `'`},
		{"tasks_deleted_by_shape", `UPDATE tasks SET deleted_by = '` + owner + `' WHERE id = '` + bins + `'`},
	} {
		refused(t, db, checkViolation, c.constraint, c.statement)
	}
	exec(t, db,
		`UPDATE tasks SET time_of_day = '23:59' WHERE id = '`+bins+`'`,
		`UPDATE tasks SET time_of_day = '00:00' WHERE id = '`+bins+`'`,
		`UPDATE tasks SET time_of_day = NULL, one_off_mode = 'no_date', one_off_date = NULL WHERE id = '`+bins+`'`,
		`UPDATE tasks SET paused_at = now() WHERE id = '`+plants+`'`,
		`UPDATE tasks SET deleted_at = now(), deleted_by = '`+owner+`' WHERE id = '`+bins+`'`,
	)
}

func TestACurrentLinkIsBetweenACurrentTaskAndACurrentItem(t *testing.T) {
	db, app := migrated(t)
	link := func(task string) string {
		return `INSERT INTO task_items (id, task_id, item_id, created_at) VALUES (gen_random_uuid(), '` + task + `', '` + filter + `', now())`
	}
	exec(t, db,
		`INSERT INTO places (id, name, name_key, position, created_at, updated_at) VALUES ('`+owner+`', 'Home', 'home', 0, now(), now())`,
		`INSERT INTO items (id, place_id, name, name_key, created_at, updated_at) VALUES ('`+filter+`', '`+owner+`', 'Filter', 'filter', now(), now())`)

	exec(t, app, link(bins), link(plants))
	refused(t, app, uniqueViolation, "task_items_current_key", link(bins))
	refused(t, app, checkViolation, "task_items_deleted_by_shape", `UPDATE task_items SET deleted_by = '`+owner+`'`)
	refused(t, app, checkViolation, "task_items_deleted_at_check", `UPDATE task_items SET deleted_at = 'infinity'`)

	exec(t, app,
		`UPDATE task_items SET deleted_at = now(), deleted_by = '`+owner+`'`,
		link(bins), // named again: the old link stays beside the new one
		`UPDATE task_items SET deleted_at = now() WHERE deleted_at IS NULL`,
		`UPDATE tasks SET deleted_at = now() WHERE id = '`+bins+`'`)
	refused(t, app, foreignKeyViolation, "task_items_task_id_fkey", link(bins))
	exec(t, app, `UPDATE items SET deleted_at = now(), deleted_by = '`+owner+`'`)
	refused(t, app, foreignKeyViolation, "task_items_item_id_fkey", link(plants))
	refused(t, app, foreignKeyViolation, "task_items_item_id_fkey", `UPDATE task_items SET deleted_at = NULL, deleted_by = NULL WHERE task_id = '`+plants+`'`)
}

func TestACurrentLinkIsBetweenACurrentTaskAndACurrentPlace(t *testing.T) {
	db, app := migrated(t)
	link := func(task, place string) string {
		return `INSERT INTO task_places (id, task_id, place_id, position, created_at)
			VALUES (gen_random_uuid(), '` + task + `', '` + place + `', 0, now())`
	}
	exec(t, db, insertPlaces...)

	exec(t, app, link(bins, room), link(plants, room), link(plants, shelf))
	refused(t, app, uniqueViolation, "task_places_current_key", link(bins, room))
	refused(t, app, checkViolation, "task_places_position_check", `UPDATE task_places SET position = -1`)
	refused(t, app, checkViolation, "task_places_deleted_by_shape", `UPDATE task_places SET deleted_by = '`+owner+`'`)
	refused(t, app, checkViolation, "task_places_deleted_at_check", `UPDATE task_places SET deleted_at = 'infinity'`)
	refused(t, app, foreignKeyViolation, "task_places_place_id_fkey", link(bins, home))
	refused(t, app, foreignKeyViolation, "task_places_place_id_fkey", `UPDATE task_places SET place_id = '`+home+`' WHERE task_id = '`+plants+`' AND place_id = '`+room+`'`)

	exec(t, app,
		`UPDATE task_places SET deleted_at = now(), deleted_by = '`+owner+`'`,
		link(bins, room), // named again: the old link stays beside the new one
		`UPDATE task_places SET deleted_at = now() WHERE deleted_at IS NULL`,
		`UPDATE tasks SET deleted_at = now() WHERE id = '`+bins+`'`)
	refused(t, app, foreignKeyViolation, "task_places_task_id_fkey", link(bins, room))
	exec(t, app, `UPDATE places SET deleted_at = now(), deleted_by = '`+owner+`' WHERE id = '`+shelf+`'`)
	refused(t, app, foreignKeyViolation, "task_places_place_id_fkey", link(plants, shelf))
	refused(t, app, foreignKeyViolation, "task_places_place_id_fkey",
		`UPDATE task_places SET deleted_at = NULL, deleted_by = NULL WHERE task_id = '`+plants+`' AND place_id = '`+shelf+`'`)
}
