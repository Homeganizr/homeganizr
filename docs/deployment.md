# Homeganizr — deployment

Status: draft, written on 2026-12-05 ahead of the code. The two-user setup described here is **not built yet**: today the app connects with a single database user, and no hosting target is chosen. This document states what a deployment will require, so that the requirement is not lost.

## Database users

Homeganizr needs **two** PostgreSQL users. This is required, not optional: it is what stops one household from ever reading another's data.

| User | Used by | Must be |
|---|---|---|
| Migration user | `homeganizr migrate` only | The owner of the database's tables. May be the database's admin user. |
| Application user | `homeganizr serve` | An ordinary user: **not** a superuser, **not** the owner of any table, and without the right to bypass row-level security. |

Why: the database filters every query to the current household by itself. PostgreSQL does not apply that filter to superusers or to a table's owner. If `serve` connects as either, the filter silently does nothing.

### Who creates the application user

- **Development (Docker):** an init script creates it automatically the first time the database container starts. Nothing to do.
- **Everywhere else:** the operator creates it by hand, once, before the first `homeganizr migrate`. Migrations do not create it. They grant it its rights on each table, and stop with a clear message if it does not exist.

### Creating it by hand

Run as the database admin, replacing the name, password and database name with your own:

```sql
CREATE ROLE homeganizr_app
  LOGIN
  NOSUPERUSER
  NOCREATEDB
  NOCREATEROLE
  NOBYPASSRLS
  PASSWORD 'choose-a-strong-password';

GRANT CONNECT ON DATABASE homeganizr TO homeganizr_app;
```

Then give each command its own connection:

| Setting | Value |
|---|---|
| `HOMEGANIZR_MIGRATE_DATABASE_URL` | Connection string of the migration user |
| `HOMEGANIZR_DATABASE_URL` | Connection string of the application user |

The setting names above are the planned ones and may change when the code lands; this document will be updated in the same pull request.

### Checking it

After `homeganizr migrate up`, this query, run as the application user, must return `f` in every column:

```sql
SELECT rolsuper, rolbypassrls, rolcreaterole FROM pg_roles WHERE rolname = current_user;
```

`homeganizr serve` will also refuse to start if it finds itself connected as a superuser or as a table owner.

## Other requirements

| Topic | Requirement |
|---|---|
| Metrics | The metrics address (`HOMEGANIZR_METRICS_ADDR`) must not be reachable from the internet. |
| Logs | The development log collector must not be used in production: it needs access to Docker itself. How logs are collected in production is decided when hosting is chosen. |
| Secrets | All configuration comes from `HOMEGANIZR_*` environment variables. Do not reuse the development passwords from `.env.example` or `compose.yaml`. |
| Migrations | Safe to run from several places at once; they take a lock. Run them before starting a new version of `serve`. |
