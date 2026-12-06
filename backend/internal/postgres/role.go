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
// a superuser, to a role with BYPASSRLS, or to a table's owner unless the
// table forces it: connected as any of them, the household filter could do
// nothing. A role that can take one of those roles (SET ROLE) counts as it.
var (
	ErrRoleSuperuser    = errors.New("the database role of database-url is a superuser, or can become one: serve needs the application role (see docs/deployment.md)")
	ErrRoleBypassesRLS  = errors.New("the database role of database-url can bypass row-level security: serve needs the application role (see docs/deployment.md)")
	ErrRoleOwnsRelation = errors.New("the database role of database-url owns tables, or can act as their owner: serve needs the application role, which owns nothing (see docs/deployment.md)")
)

// roleQuery describes the connected role. Membership counts with or without
// inheritance ('MEMBER': the right to SET ROLE), and includes the role
// itself.
const roleQuery = `
SELECT
    EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolsuper AND pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolbypassrls AND pg_has_role(current_user, r.oid, 'MEMBER')),
    EXISTS (
        SELECT 1
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
          AND n.nspname NOT IN ('pg_catalog', 'information_schema')
          AND n.nspname NOT LIKE 'pg\_toast%'
          AND n.nspname NOT LIKE 'pg\_temp\_%'
          AND pg_has_role(current_user, c.relowner, 'MEMBER')
    )`

// CheckApplicationRole refuses a connection whose role could escape
// row-level security: a superuser, a role that can bypass it, or the owner
// of any table (or a role that can act as one of these). serve calls it at
// start-up, before it serves anything.
func CheckApplicationRole(ctx context.Context, pool *pgxpool.Pool) error {
	var superuser, bypass, owns bool
	if err := pool.QueryRow(ctx, roleQuery).Scan(&superuser, &bypass, &owns); err != nil {
		return fmt.Errorf("check the database role: %w", err)
	}
	var errs []error
	if superuser {
		errs = append(errs, ErrRoleSuperuser)
	}
	if bypass {
		errs = append(errs, ErrRoleBypassesRLS)
	}
	if owns {
		errs = append(errs, ErrRoleOwnsRelation)
	}
	if len(errs) > 0 {
		return errors.Join(errs...)
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "database role checked: row-level security applies")
	return nil
}
