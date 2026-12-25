package postgres

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Why serve refuses its database role: the application must not be able to
// change the schema, nor to take apart what the schema enforces (its
// triggers, its missing right to delete). A role that can take another one
// (SET ROLE) counts as it.
var (
	ErrRoleSuperuser = errors.New("the database role of database-url is a superuser: serve needs the application role (see docs/deployment.md)")
	ErrRoleOwns      = errors.New("the database role of database-url owns the database, a schema or a table: serve needs the application role, which owns nothing (see docs/deployment.md)")
	ErrRolePowerful  = errors.New("the database role of database-url can give itself other roles (CREATEROLE), write all data, or write files or run programs on the database server: serve needs the application role, which has none of these rights (see docs/deployment.md)")
	ErrRoleCanCreate = errors.New("the database role of database-url can create objects in the database or in a schema: serve needs the application role, which creates nothing (see docs/deployment.md)")
)

// roleQuery describes the connected role: whether it is a superuser, whether
// it has a right far above the application's, whether it owns anything,
// whether it can create anything.
const roleQuery = `
WITH app_schemas AS (
    SELECT oid, nspowner FROM pg_catalog.pg_namespace
    WHERE nspname <> 'information_schema' AND nspname NOT LIKE 'pg\_%'
)
SELECT
    EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolsuper AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles r
        WHERE (r.rolcreaterole OR r.rolname IN ('pg_write_all_data', 'pg_write_server_files', 'pg_execute_server_program'))
            AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')
    ),
    EXISTS (
        SELECT 1 FROM (
            SELECT datdba AS owner FROM pg_catalog.pg_database WHERE datname = pg_catalog.current_database()
            UNION SELECT nspowner FROM app_schemas
            UNION SELECT c.relowner FROM pg_catalog.pg_class c JOIN app_schemas s ON s.oid = c.relnamespace
        ) o WHERE pg_catalog.pg_has_role(current_user, o.owner, 'MEMBER')
    ),
    pg_catalog.has_database_privilege(current_user, pg_catalog.current_database(), 'CREATE')
        OR EXISTS (SELECT 1 FROM app_schemas s WHERE pg_catalog.has_schema_privilege(current_user, s.oid, 'CREATE'))`

// CheckApplicationRole refuses a connection whose role could change the
// schema or get around its grants, with every reason that applies. serve calls it before it serves
// anything.
func CheckApplicationRole(ctx context.Context, pool *pgxpool.Pool) error {
	var superuser, powerful, owns, creates bool
	if err := pool.QueryRow(ctx, roleQuery).Scan(&superuser, &powerful, &owns, &creates); err != nil {
		return fmt.Errorf("check the database role: %w", err)
	}
	var errs []error
	if superuser {
		errs = append(errs, ErrRoleSuperuser)
	}
	if powerful {
		errs = append(errs, ErrRolePowerful)
	}
	if owns {
		errs = append(errs, ErrRoleOwns)
	}
	if creates {
		errs = append(errs, ErrRoleCanCreate)
	}
	return errors.Join(errs...)
}
