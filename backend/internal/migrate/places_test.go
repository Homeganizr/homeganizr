package migrate_test

import (
	"database/sql"
	"io"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/migrate"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

const (
	roomsHousehold   = "00000000-0000-0000-0000-000000000001"
	noRoomsHousehold = "00000000-0000-0000-0000-000000000002"
	roomsOwner       = "00000000-0000-0000-0000-000000000003"
	roomA            = "00000000-0000-0000-0000-00000000000a"
	roomB            = "00000000-0000-0000-0000-00000000000b"
	roomC            = "00000000-0000-0000-0000-00000000000c"
	removedRoom      = "00000000-0000-0000-0000-00000000000d"
)

// roomsDB is a database as it was before the places, with the rooms, tasks
// and agent tools of two households, read and written past row-level
// security.
func roomsDB(t *testing.T) (string, *sql.DB) {
	t.Helper()
	url := testdb.New(t)
	testdb.AppURL(t, url)
	run(t, url, migrate.Up)
	rollBackPlaces(t, url)
	db, err := migrate.OpenDB(testdb.SuperuserURL(t, url), migrate.LockTimeout)
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })
	for _, statement := range []string{
		`INSERT INTO households (id, time_zone, agent_disabled_tools) VALUES
			('` + roomsHousehold + `', 'UTC', '{delete_task,reorder_rooms,list_rooms}'), ('` + noRoomsHousehold + `', 'UTC', '{delete_task}')`,
		`INSERT INTO members (household_id, id, name, colour, language, owner) VALUES ('` + roomsHousehold + `', '` + roomsOwner + `', 'Owner', 'magenta', 'en', true)`,
		`INSERT INTO credentials (household_id, member_id, email, password_hash) VALUES ('` + roomsHousehold + `', '` + roomsOwner + `', 'a@example.com', '$argon2id$x')`,
		`INSERT INTO rooms (household_id, id, name, name_key, position) VALUES
			('` + roomsHousehold + `', '` + roomC + `', 'C', 'c', 7), ('` + roomsHousehold + `', '` + roomA + `', 'A', 'a', 0), ('` + roomsHousehold + `', '` + roomB + `', 'B', 'b', 3)`,
		// A removed room whose name and position another one has now.
		`INSERT INTO rooms (household_id, id, name, name_key, position, deleted_at, deleted_by) VALUES
			('` + roomsHousehold + `', '` + removedRoom + `', 'A', 'a', 0, now(), '` + roomsOwner + `')`,
		`INSERT INTO tasks (household_id, id, title, schedule_kind, one_off_mode, room_id) VALUES
			('` + roomsHousehold + `', gen_random_uuid(), 'in B', 'one_off', 'no_date', '` + roomB + `'),
			('` + roomsHousehold + `', gen_random_uuid(), 'nowhere', 'one_off', 'no_date', NULL)`,
		`INSERT INTO agent_tokens (household_id, member_id, id, token_hash, name, access, tools, created_at, expires_at) VALUES
			('` + roomsHousehold + `', '` + roomsOwner + `', gen_random_uuid(), sha256('t'::bytea), 'Bot', 'read_write', '{list_rooms,create_room,reorder_rooms,get_now}', now(), now() + interval '1 day')`,
	} {
		_, err := db.ExecContext(t.Context(), statement)
		require.NoError(t, err, statement)
	}
	return url, db
}

func text(t *testing.T, db *sql.DB, query string, args ...any) string {
	t.Helper()
	var s string
	require.NoError(t, db.QueryRowContext(t.Context(), query, args...).Scan(&s))
	return s
}

const roomsAsTheyWere = `SELECT jsonb_build_array(
	(SELECT jsonb_agg(to_jsonb(r) - 'version' ORDER BY id) FROM rooms r), (SELECT jsonb_agg(t ORDER BY id) FROM tasks t),
	(SELECT jsonb_agg(tools) FROM agent_tokens), (SELECT jsonb_agg(agent_disabled_tools ORDER BY id) FROM households))::text`

// schema describes what the migration touches: columns, constraints,
// indexes, policies, triggers, functions and rights.
const schema = `SELECT string_agg(d, E'\n' ORDER BY d) FROM (
	SELECT table_name || ' ' || column_name || ' ' || data_type || ' ' || is_nullable FROM information_schema.columns WHERE table_schema = 'public'
	UNION ALL SELECT conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE connamespace = 'public'::regnamespace
	UNION ALL SELECT indexdef FROM pg_indexes WHERE schemaname = 'public'
	UNION ALL SELECT polrelid::regclass || ' ' || polname || ' ' || polcmd::text || ' ' || coalesce(pg_get_expr(polqual, polrelid), '') FROM pg_policy
	UNION ALL SELECT pg_get_triggerdef(oid) FROM pg_trigger WHERE NOT tgisinternal
	UNION ALL SELECT oid::regprocedure || ' ' || prosrc || coalesce(proacl::text, '') FROM pg_proc WHERE pronamespace = 'public'::regnamespace
	UNION ALL SELECT oid::regclass || ' ' || relrowsecurity || ' ' || relforcerowsecurity || coalesce(relacl::text, '') FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind = 'r'
	UNION ALL SELECT attrelid::regclass || ' ' || attname || attacl::text FROM pg_attribute WHERE attacl IS NOT NULL AND NOT attisdropped
) AS all_of_it(d)`

func TestRoomsBecomePlacesAndBack(t *testing.T) {
	url, db := roomsDB(t)
	before, schemaBefore := text(t, db, roomsAsTheyWere), text(t, db, schema)
	run(t, url, migrate.Up)

	tree := `SELECT coalesce(string_agg(p.name, ' ' ORDER BY p.position), '') FROM places p JOIN places home ON home.id = p.parent_id
		WHERE home.household_id = $1 AND home.parent_id IS NULL AND home.name = 'Home' AND home.name_key = 'home' AND p.deleted_at IS NULL`
	assert.Equal(t, "A B C", text(t, db, tree, roomsHousehold), "the rooms are inside Home, in their order")
	assert.Empty(t, text(t, db, tree, noRoomsHousehold))
	assert.Equal(t, "2", text(t, db, `SELECT count(*) FROM places WHERE parent_id IS NULL`), "one Home each, a household without rooms too")
	assert.Equal(t, "7", text(t, db, `SELECT min(substr(id::text, 15, 1)) FROM places WHERE parent_id IS NULL`), "a version 7 id")
	assert.Equal(t, "true", text(t, db, `SELECT bool_and(abs(extract(epoch FROM now()) * 1000 - ('x' || lpad(replace(left(id::text, 13), '-', ''), 16, '0'))::bit(64)::bigint) < 600000
		AND substr(id::text, 20, 1) IN ('8', '9', 'a', 'b')) FROM places WHERE parent_id IS NULL`), "made now")
	assert.Equal(t, "B", text(t, db, `SELECT p.name FROM tasks t JOIN places p ON p.id = t.place_id WHERE t.title = 'in B'`), "a task keeps its place")
	assert.Equal(t, "1", text(t, db, `SELECT count(*) FROM tasks WHERE place_id IS NULL`))
	assert.Equal(t, "{delete_task,reorder_places,list_places,move_place}", text(t, db, `SELECT agent_disabled_tools::text FROM households WHERE id = $1`, roomsHousehold), "what was off stays off")
	assert.Equal(t, "{delete_task}", text(t, db, `SELECT agent_disabled_tools::text FROM households WHERE id = $1`, noRoomsHousehold))
	assert.Equal(t, "{list_places,create_place,reorder_places,get_now}", text(t, db, `SELECT tools::text FROM agent_tokens`), "a token gains no tool")
	assert.Equal(t, "true", text(t, db, `SELECT bool_and(relrowsecurity AND relforcerowsecurity) FROM pg_class
		WHERE oid IN ('places'::regclass, 'households'::regclass, 'agent_tokens'::regclass)`), "row-level security is forced again")
	placesSchema := text(t, db, schema)

	// The old app has no name for moving a place: that one stays as it is on
	// the way down, so it is taken off here to compare the rest.
	_, err := db.ExecContext(t.Context(), `UPDATE households SET agent_disabled_tools = array_remove(agent_disabled_tools, 'move_place')`)
	require.NoError(t, err)
	rollBackPlaces(t, url)
	assert.JSONEq(t, before, text(t, db, roomsAsTheyWere))
	assert.Equal(t, schemaBefore, text(t, db, schema))

	run(t, url, migrate.Up)
	assert.Equal(t, "A B C", text(t, db, tree, roomsHousehold))
	assert.Equal(t, "B", text(t, db, `SELECT p.name FROM tasks t JOIN places p ON p.id = t.place_id WHERE t.title = 'in B'`))
	assert.Equal(t, placesSchema, text(t, db, schema))
}

// The rooms cannot hold a deeper place, in use or deleted: the way down
// stops, says why, and changes nothing.
func TestPlacesRollbackRefusesToLoseDeeperPlaces(t *testing.T) {
	for name, deleted := range map[string]string{"in use": "NULL, NULL", "deleted": "now(), '" + roomsOwner + "'"} {
		t.Run(name, func(t *testing.T) {
			url, db := roomsDB(t)
			run(t, url, migrate.Up)
			_, err := db.ExecContext(t.Context(), `INSERT INTO places (household_id, id, parent_id, name, name_key, position, deleted_at, deleted_by)
				VALUES ($1, gen_random_uuid(), $2, 'Shelf', 'shelf', 0, `+deleted+`)`, roomsHousehold, roomA)
			require.NoError(t, err)
			rollBackItems(t, url)
			const all = `SELECT jsonb_agg(p ORDER BY id)::text FROM places p`
			before, schemaBefore := text(t, db, all), text(t, db, schema)

			ctx, _ := logtest.Context(t, t.Context())
			err = migrate.Run(ctx, cfg(url), migrate.Down, io.Discard)
			var pgErr *pgconn.PgError
			require.ErrorAs(t, err, &pgErr)
			assert.Equal(t, "55000", pgErr.Code)
			assert.Equal(t, "places rollback would lose places deeper than a room", pgErr.Message)
			assert.Equal(t, before, text(t, db, all))
			assert.Equal(t, schemaBefore, text(t, db, schema))
			assert.Len(t, run(t, url, migrate.Up).Find("migration applied"), 4, "it is still applied: only what came after it comes back")
		})
	}
}

// The way down takes the items away and leaves everything else as it was, the
// function that removes a place included; the way up brings it all back.
func TestItemsUpAndDown(t *testing.T) {
	url, db := roomsDB(t)
	run(t, url, migrate.Up)
	withItems := text(t, db, schema)
	rollBackItems(t, url)
	without := text(t, db, schema)
	assert.NotContains(t, without, "items")
	run(t, url, migrate.Up)
	assert.Equal(t, withItems, text(t, db, schema))
	_, err := db.ExecContext(t.Context(), `INSERT INTO items (household_id, id, place_id, name, name_key, created_at, updated_at)
		VALUES ($1, gen_random_uuid(), $2, 'Drill', 'drill', now(), now())`, roomsHousehold, roomA)
	require.NoError(t, err)
	rollBackItems(t, url)
	assert.Equal(t, without, text(t, db, schema))
}

// The way down takes the pictures away and leaves everything else as it was.
// It refuses while files are known: after it, nothing could erase them.
func TestPicturesUpAndDown(t *testing.T) {
	url, db := roomsDB(t)
	run(t, url, migrate.Up)
	rollBackAppDevices(t, url)
	with := text(t, db, schema)
	run(t, url, migrate.Down)
	without := text(t, db, schema)
	assert.NotContains(t, without, "picture")
	run(t, url, migrate.Up)
	rollBackAppDevices(t, url)
	assert.Equal(t, with, text(t, db, schema))

	refused := func(why string) {
		t.Helper()
		ctx, _ := logtest.Context(t, t.Context())
		err := migrate.Run(ctx, cfg(url), migrate.Down, io.Discard)
		var pgErr *pgconn.PgError
		require.ErrorAs(t, err, &pgErr, why)
		assert.Equal(t, "55000", pgErr.Code, why)
		assert.Equal(t, with, text(t, db, schema), why)
	}
	do := func(sql string, args ...any) {
		t.Helper()
		_, err := db.ExecContext(t.Context(), sql, args...)
		require.NoError(t, err)
	}
	const key = "aaaa0000bbbb1111aaaa0000bbbb1111"
	do(`SELECT plan_picture($1, now())`, key)
	do(`INSERT INTO pictures (id, household_id, place_id, storage_key, width, height, created_at)
		VALUES (gen_random_uuid(), $1, $2, $3, 10, 10, now())`, roomsHousehold, roomA, key)
	refused("a picture is stored")
	do(`DELETE FROM pictures`)
	refused("its files are not erased")
	do(`SELECT take_picture_erasures(now(), 10)`)
	do(`SELECT picture_erased($1)`, key)
	run(t, url, migrate.Down)
	assert.Equal(t, without, text(t, db, schema))
}

// A picture that is being added when the migration is undone is not lost: the
// check waits for it, and then finds it. Neither do the two wait for each other
// when the request has only read the items so far.
func TestUndoingPicturesWaitsForOneBeingAdded(t *testing.T) {
	for name, before := range map[string]bool{"its row is written": true, "only the items are read": false} {
		t.Run(name, func(t *testing.T) {
			url, db := roomsDB(t)
			run(t, url, migrate.Up)
			rollBackAppDevices(t, url)
			tx, err := db.BeginTx(t.Context(), nil)
			require.NoError(t, err)
			defer func() { _ = tx.Rollback() }()
			const key = "aaaa0000bbbb1111aaaa0000bbbb1111"
			add := func() {
				t.Helper()
				_, err = tx.ExecContext(t.Context(), `SELECT plan_picture($1, now())`, key)
				require.NoError(t, err)
				_, err = tx.ExecContext(t.Context(), `INSERT INTO pictures (id, household_id, place_id, storage_key, width, height, created_at)
					VALUES (gen_random_uuid(), $1, $2, $3, 10, 10, now())`, roomsHousehold, roomA, key)
				require.NoError(t, err)
			}
			_, err = tx.ExecContext(t.Context(), `SELECT count(*) FROM items`)
			require.NoError(t, err)
			if before {
				add()
			}

			down := make(chan error, 1)
			ctx, _ := logtest.Context(t, t.Context())
			go func() { down <- migrate.Run(ctx, cfg(url), migrate.Down, io.Discard) }()
			require.Eventually(t, func() bool {
				var waiting bool
				require.NoError(t, db.QueryRowContext(t.Context(), `SELECT EXISTS (SELECT 1 FROM pg_locks l JOIN pg_database d ON d.oid = l.database
					WHERE d.datname = current_database() AND NOT l.granted)`).Scan(&waiting))
				return waiting
			}, 10*time.Second, 10*time.Millisecond, "undoing waits")
			if !before {
				add()
			}
			require.NoError(t, tx.Commit())
			var pgErr *pgconn.PgError
			require.ErrorAs(t, <-down, &pgErr)
			assert.Equal(t, "55000", pgErr.Code)
			var pictures int
			require.NoError(t, db.QueryRowContext(t.Context(), `SELECT count(*) FROM pictures`).Scan(&pictures))
			assert.Equal(t, 1, pictures)
		})
	}
}
