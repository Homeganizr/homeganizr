# Homeganizr — deployment

Status: the two-user setup described here is built. No hosting target is chosen yet.

## Database users

Homeganizr needs PostgreSQL 15 or later, and **two** PostgreSQL users. This is required, not optional: it is what stops one household from ever reading another's data.

| User | Used by | Must be |
|---|---|---|
| Migration user | `homeganizr migrate` only | The owner of the database's tables. May be the database's admin user. |
| Application user | `homeganizr serve` | An ordinary user: **not** a superuser, **not** the owner of the database, of a schema or of any table, without the right to bypass row-level security, to create roles or to create objects in the database or its schemas, and not a member of PostgreSQL's built-in all-data, maintenance or server-file roles. |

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
| `HOMEGANIZR_MIGRATE_APP_ROLE` | The application user's name, if it is not `homeganizr_app`. Migrations grant this user its rights. |

### Checking it

After `homeganizr migrate up`, this query, run as the application user, must return `f` in every column:

```sql
SELECT rolsuper, rolbypassrls, rolcreaterole FROM pg_roles WHERE rolname = current_user;
```

`homeganizr serve` checks more than this query and refuses to start if its user breaks any rule in the table above, or if the server is older than PostgreSQL 15.

## Other requirements

| Topic | Requirement |
|---|---|
| Metrics | The metrics address (`HOMEGANIZR_METRICS_ADDR`) must not be reachable from the internet. |
| Logs | The development log collector must not be used in production: it needs access to Docker itself. How logs are collected in production is decided when hosting is chosen. |
| Secrets | All configuration comes from `HOMEGANIZR_*` environment variables. Do not reuse the development passwords from `.env.example` or `compose.yaml`. |
| Sign-in cookie | `HOMEGANIZR_SESSION_COOKIE_SECURE` is on by default and must stay on: serve the app over HTTPS. |
| Behind a proxy | Set `HOMEGANIZR_HTTP_TRUSTED_PROXIES` to your proxy's addresses. Without it every visitor appears to come from the proxy, and the limits on wrong sign-in tries and on household creation count them as one. |
| Who may create a household | Anyone who reaches the app, by default. Set `HOMEGANIZR_HOUSEHOLDS_CREATION_OPEN=false` once your household exists if the app is reachable from the internet. `HOMEGANIZR_HOUSEHOLDS_CREATION_LIMIT` (5) and `HOMEGANIZR_HOUSEHOLDS_CREATION_WINDOW` (1h) limit creation per network address. |
| Sign-in limits | `HOMEGANIZR_SIGN_IN_EMAIL_LIMIT` (50) wrong tries for one email from all addresses within `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` (1h) pause that email. |
| Clean-up | Expired sessions and old counters are removed every `HOMEGANIZR_SWEEP_INTERVAL` (1h). |
| Migrations | Safe to run from several places at once; they take a lock. Run them before starting a new version of `serve`. |
