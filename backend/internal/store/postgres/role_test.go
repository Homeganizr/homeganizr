package postgres

import (
	"context"
	"crypto/rand"
	"net/url"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// serve refuses every role that could change the schema or get around its
// grants, by itself or by becoming another role.
func TestCheckApplicationRole(t *testing.T) {
	d := newTestDB(t)
	superuser, err := NewPool(t.Context(), testdb.SuperuserURL(t, d.ownerURL), testPoolCfg)
	require.NoError(t, err)
	t.Cleanup(superuser.Close)
	var database string
	require.NoError(t, superuser.QueryRow(t.Context(), `SELECT quote_ident(current_database())`).Scan(&database))

	require.NoError(t, CheckApplicationRole(t.Context(), d.app), "the application role passes")
	require.ErrorIs(t, CheckApplicationRole(t.Context(), superuser), ErrRoleSuperuser)
	require.ErrorIs(t, CheckApplicationRole(t.Context(), d.owner), ErrRoleOwns)
	require.ErrorIs(t, CheckApplicationRole(t.Context(), d.owner), ErrRoleCanCreate)

	// role makes a login role, runs setup, in which ROLE_NAME is its name, and
	// returns a pool connected as it.
	role := func(t *testing.T, setup ...string) (pool *pgxpool.Pool, name string) {
		t.Helper()
		name = "hz_test_role_" + strings.ToLower(rand.Text())
		run := func(ctx context.Context, sql string) error {
			_, err := superuser.Exec(ctx, strings.ReplaceAll(sql, "ROLE_NAME", name))
			return err
		}
		_, err := superuser.Exec(t.Context(), `CREATE ROLE `+name+` LOGIN NOINHERIT PASSWORD 'test-only'`)
		require.NoError(t, err)
		t.Cleanup(func() {
			ctx := context.WithoutCancel(t.Context())
			assert.NoError(t, run(ctx, `DROP OWNED BY ROLE_NAME CASCADE`))
			_, err := superuser.Exec(ctx, `DROP ROLE `+name)
			assert.NoError(t, err)
		})
		for _, sql := range setup {
			require.NoError(t, run(t.Context(), sql), sql)
		}
		u, err := url.Parse(d.ownerURL)
		require.NoError(t, err)
		u.User = url.UserPassword(name, "test-only")
		pool, err = NewPool(t.Context(), u.String(), testPoolCfg)
		require.NoError(t, err)
		t.Cleanup(pool.Close)
		return pool, pgx.Identifier{name}.Sanitize()
	}
	for name, c := range map[string]struct {
		setup string
		want  error
	}{
		"owns a table":                    {`CREATE TABLE theirs (); ALTER TABLE theirs OWNER TO ROLE_NAME`, ErrRoleOwns},
		"owns a schema":                   {`CREATE SCHEMA theirs AUTHORIZATION ROLE_NAME`, ErrRoleOwns},
		"may create in schema public":     {`GRANT CREATE ON SCHEMA public TO ROLE_NAME`, ErrRoleCanCreate},
		"may create schemas":              {`GRANT CREATE ON DATABASE ` + database + ` TO ROLE_NAME`, ErrRoleCanCreate},
		"can give itself other roles":     {`ALTER ROLE ROLE_NAME CREATEROLE`, ErrRolePowerful},
		"can write all data":              {`GRANT pg_write_all_data TO ROLE_NAME`, ErrRolePowerful},
		"can write files on the server":   {`GRANT pg_write_server_files TO ROLE_NAME`, ErrRolePowerful},
		"can run programs on the server":  {`GRANT pg_execute_server_program TO ROLE_NAME`, ErrRolePowerful},
		"can become the owner of a table": {`CREATE TABLE others (); GRANT ` + ownerRole(t, d) + ` TO ROLE_NAME`, ErrRoleOwns},
	} {
		t.Run(name, func(t *testing.T) {
			pool, _ := role(t, c.setup)
			assert.ErrorIs(t, CheckApplicationRole(t.Context(), pool), c.want)
		})
	}
	t.Run("can become a superuser", func(t *testing.T) {
		_, super := role(t)
		_, err := superuser.Exec(t.Context(), `ALTER ROLE `+super+` SUPERUSER`)
		require.NoError(t, err)
		pool, _ := role(t, `GRANT `+super+` TO ROLE_NAME`)
		assert.ErrorIs(t, CheckApplicationRole(t.Context(), pool), ErrRoleSuperuser)
	})
	t.Run("everybody may create in schema public", func(t *testing.T) {
		_, err := superuser.Exec(t.Context(), `GRANT CREATE ON SCHEMA public TO PUBLIC`)
		require.NoError(t, err)
		assert.ErrorIs(t, CheckApplicationRole(t.Context(), d.app), ErrRoleCanCreate)
	})
}

func ownerRole(t *testing.T, d testDB) string {
	t.Helper()
	var name string
	require.NoError(t, d.owner.QueryRow(t.Context(), `SELECT quote_ident(current_user)`).Scan(&name))
	return name
}
