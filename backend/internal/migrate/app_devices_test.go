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

const (
	appDevicesHousehold = "0193a000-0000-7000-8000-000000000001"
	appDevicesMember    = "0193a000-0000-7000-8000-000000000002"
	insertDevice        = `INSERT INTO devices (id, household_id, member_id, marker_hash, browser, system, created_at, last_used_at)
		VALUES (gen_random_uuid(), '` + appDevicesHousehold + `', '` + appDevicesMember + `', sha256($1::text::bytea), $1::text, 'ios', now(), now())`
)

// appDevicesDB is a migrated database with one member, read and written past
// row-level security.
func appDevicesDB(t *testing.T) (string, *sql.DB) {
	t.Helper()
	url := testdb.New(t)
	testdb.AppURL(t, url)
	run(t, url, migrate.Up)
	db, err := migrate.OpenDB(testdb.SuperuserURL(t, url), migrate.LockTimeout)
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })
	exec(t, db,
		`INSERT INTO households (id, time_zone) VALUES ('`+appDevicesHousehold+`', 'Europe/Paris')`,
		`INSERT INTO members (id, household_id, name, colour, language, owner) VALUES ('`+appDevicesMember+`', '`+appDevicesHousehold+`', 'Ada', 'magenta', 'en', true)`,
	)
	return url, db
}

// On the way down a device of the app becomes "other" and keeps the rest; the
// table's protections are back afterwards, and the word is refused until the
// migration is applied again.
func TestDevicesOfTheAppBecomeOtherOnTheWayDown(t *testing.T) {
	url, db := appDevicesDB(t)
	insert := func(browser string) error {
		_, err := db.ExecContext(t.Context(), insertDevice, browser)
		return err
	}
	refused := func(browser string) {
		t.Helper()
		var pgErr *pgconn.PgError
		require.ErrorAs(t, insert(browser), &pgErr)
		assert.Equal(t, "devices_browser_check", pgErr.ConstraintName)
	}
	const (
		// What the way down lifts for its update, and whether the check has read every row.
		guards = `SELECT concat_ws(' ', relrowsecurity, relforcerowsecurity,
			(SELECT string_agg(tgname || tgenabled::text, ',' ORDER BY tgname) FROM pg_trigger WHERE tgrelid = c.oid AND NOT tgisinternal),
			(SELECT convalidated FROM pg_constraint WHERE conrelid = c.oid AND conname = 'devices_browser_check'))
			FROM pg_class c WHERE oid = 'public.devices'::regclass`
		remembered = `SELECT browser || ' ' || system FROM devices WHERE marker_hash = sha256($1::text::bytea)`
	)
	require.NoError(t, insert("app"))
	require.NoError(t, insert("safari"))
	refused("newer")
	before, upSchema := text(t, db, guards), text(t, db, schema)
	assert.Equal(t, "t t devices_identity_update_limitsO,devices_live_memberO t", before)

	rollBackAppDevices(t, url)
	assert.Equal(t, "other ios", text(t, db, remembered, "app"), "still remembered")
	assert.Equal(t, "safari ios", text(t, db, remembered, "safari"))
	assert.Equal(t, before, text(t, db, guards))
	exec(t, db, `DELETE FROM devices WHERE browser = 'other'`)
	refused("app")

	// A run that stopped after the first of its two steps can run again.
	exec(t, db, `ALTER TABLE devices DROP CONSTRAINT devices_browser_check, ADD CONSTRAINT devices_browser_check CHECK (browser <> 'half') NOT VALID`)
	run(t, url, migrate.Up)
	assert.Equal(t, before, text(t, db, guards))
	assert.Equal(t, upSchema, text(t, db, schema))
	require.NoError(t, insert("app"))
	assert.Equal(t, "app ios", text(t, db, remembered, "app"))
}
