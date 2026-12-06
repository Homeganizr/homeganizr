package postgres

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Why serve refuses its database role. Row-level security does not apply to
// a superuser or to a role with BYPASSRLS. A role that owns a table, the
// database or a schema, or that can create objects, can take the policies
// apart or step around them: drop a protected table and create an
// unprotected one in its place, or plant a function that a later migration
// runs. A built-in role that reads or writes all data ignores the policies,
// and one that reaches the server's files or programs is a superuser in all
// but name. A role that can create roles can grant itself any of these. A
// role that can take one of those roles (SET ROLE) counts as it.
//
// Also refused, because they read household data or secrets past the
// policies: REPLICATION (a base backup or logical decoding hands over every
// row, hashes included, with no policy applied), and the built-in roles that
// read the server's state: pg_read_all_stats (the text of every session's
// current query, the migration role's and an administrator's included),
// pg_read_all_settings (every setting, such as primary_conninfo, which can
// hold a replication password), pg_stat_scan_tables (functions that measure
// the protected tables, such as how many accounts exist) and pg_monitor,
// which holds all three. CREATEDB is refused too: the app never needs it, the
// documented role does not have it, and it lets SQL run as the role create
// databases of its own on the server.
//
// Accepted, because they reach no data: pg_signal_backend (cancel other
// non-superuser sessions), pg_checkpoint, pg_use_reserved_connections and
// pg_create_subscription (which also needs CREATE on the database, refused
// above).
var (
	ErrRoleSuperuser    = errors.New("the database role of database-url is a superuser, or can become one: serve needs the application role (see docs/deployment.md)")
	ErrRoleBypassesRLS  = errors.New("the database role of database-url can bypass row-level security: serve needs the application role (see docs/deployment.md)")
	ErrRoleOwnsRelation = errors.New("the database role of database-url owns tables, or can act as their owner: serve needs the application role, which owns nothing (see docs/deployment.md)")
	ErrRoleOwnsDatabase = errors.New("the database role of database-url owns the database, or can act as its owner: serve needs the application role, which owns nothing (see docs/deployment.md)")
	ErrRoleCanCreate    = errors.New("the database role of database-url owns a schema, or can create objects in the database or in a schema: serve needs the application role, which creates nothing (see docs/deployment.md)")
	ErrRoleBuiltIn      = errors.New("the database role of database-url is a member of a built-in role that reads or writes all data, maintains every table or reaches the server's files (pg_read_all_data, pg_write_all_data, pg_maintain, pg_read_server_files, pg_write_server_files, pg_execute_server_program): serve needs the application role (see docs/deployment.md)")
	ErrRoleCreatesRoles = errors.New("the database role of database-url can create roles: serve needs the application role (see docs/deployment.md)")
	ErrRoleTableRights  = errors.New("the database role of database-url holds TRUNCATE, TRIGGER or REFERENCES on a table: serve needs the application role, which the migrations grant only what the app uses (see docs/deployment.md)")
	ErrRoleReplication  = errors.New("the database role of database-url can replicate (REPLICATION), which reads every row with no row-level security: serve needs the application role (see docs/deployment.md)")
	ErrRoleCreatesDBs   = errors.New("the database role of database-url can create databases (CREATEDB): serve needs the application role (see docs/deployment.md)")
	ErrRoleReadsServer  = errors.New("the database role of database-url is a member of a built-in role that reads other sessions' queries, the server's settings or measures of every table (pg_read_all_stats, pg_read_all_settings, pg_stat_scan_tables, pg_monitor): serve needs the application role (see docs/deployment.md)")
)

// roleQuery describes the connected role. Membership counts with or without
// inheritance ('MEMBER': the right to SET ROLE), and includes the role
// itself; privilege checks count what is granted to PUBLIC and to the roles
// it inherits. System schemas (pg_catalog, information_schema, TOAST and
// temporary schemas) are left out.
const roleQuery = `
WITH app_schemas AS (
    SELECT n.oid, n.nspowner
    FROM pg_catalog.pg_namespace n
    WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
      AND n.nspname NOT LIKE 'pg\_toast%'
      AND n.nspname NOT LIKE 'pg\_temp\_%'
), app_relations AS (
    SELECT c.oid, c.relowner, c.relkind
    FROM pg_catalog.pg_class c
    JOIN app_schemas s ON s.oid = c.relnamespace
    WHERE c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
)
SELECT
    EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolsuper AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolbypassrls AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (SELECT 1 FROM app_relations c WHERE pg_catalog.pg_has_role(current_user, c.relowner, 'MEMBER')),
    EXISTS (
        SELECT 1 FROM pg_catalog.pg_database d
        WHERE d.datname = pg_catalog.current_database() AND pg_catalog.pg_has_role(current_user, d.datdba, 'MEMBER')
    ),
    pg_catalog.has_database_privilege(current_user, pg_catalog.current_database(), 'CREATE')
        OR EXISTS (
            SELECT 1 FROM app_schemas s
            WHERE pg_catalog.pg_has_role(current_user, s.nspowner, 'MEMBER')
               OR pg_catalog.has_schema_privilege(current_user, s.oid, 'CREATE')
        ),
    EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles r
        WHERE r.rolname IN ('pg_read_all_data', 'pg_write_all_data', 'pg_maintain',
                            'pg_read_server_files', 'pg_write_server_files', 'pg_execute_server_program')
          AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')
    ),
    EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolcreaterole AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (
        SELECT 1 FROM app_relations c
        WHERE c.relkind IN ('r', 'p', 'f')
          AND pg_catalog.has_table_privilege(current_user, c.oid, 'TRUNCATE, TRIGGER, REFERENCES')
    ),
    EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolreplication AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolcreatedb AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles r
        WHERE r.rolname IN ('pg_read_all_stats', 'pg_read_all_settings', 'pg_stat_scan_tables', 'pg_monitor')
          AND pg_catalog.pg_has_role(current_user, r.oid, 'MEMBER')
    )`

// CheckApplicationRole refuses a connection whose role could escape or take
// apart row-level security (see the errors above). serve calls it at
// start-up, before it serves anything. It returns every reason that applies.
func CheckApplicationRole(ctx context.Context, pool *pgxpool.Pool) error {
	// In the order of the query's columns.
	reasons := []error{
		ErrRoleSuperuser, ErrRoleBypassesRLS, ErrRoleOwnsRelation, ErrRoleOwnsDatabase,
		ErrRoleCanCreate, ErrRoleBuiltIn, ErrRoleCreatesRoles, ErrRoleTableRights,
		ErrRoleReplication, ErrRoleCreatesDBs, ErrRoleReadsServer,
	}
	refused := make([]bool, len(reasons))
	dest := make([]any, len(reasons))
	for i := range refused {
		dest[i] = &refused[i]
	}
	if err := pool.QueryRow(ctx, roleQuery).Scan(dest...); err != nil {
		return fmt.Errorf("check the database role: %w", err)
	}
	var errs []error
	for i, r := range refused {
		if r {
			errs = append(errs, reasons[i])
		}
	}
	if len(errs) > 0 {
		return errors.Join(errs...)
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "database role checked: row-level security applies")
	return nil
}
