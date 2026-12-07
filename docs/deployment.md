# Homeganizr — deployment

Status: the two-user database setup and SMTP configuration described here are built. No hosting target is chosen yet.

## Database users

Homeganizr needs PostgreSQL 15 or later, a database in the UTF-8 encoding (lengths of names are counted in characters, which another encoding would count wrongly), and **two** PostgreSQL users. This is required, not optional: it is what stops one household from ever reading another's data.

| User | Used by | Must be |
|---|---|---|
| Migration user | `homeganizr migrate` only | The owner of the database's tables. May be the database's admin user. |
| Application user | `homeganizr serve` | An ordinary user: **not** a superuser, **not** the owner of the database, of a schema or of any table, without the right to bypass row-level security, to create roles or databases, to replicate, or to create objects in the database or its schemas, and not a member of PostgreSQL's built-in all-data, maintenance, monitoring or server-file roles. |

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
  NOREPLICATION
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
SELECT rolsuper, rolbypassrls, rolcreaterole, rolcreatedb, rolreplication FROM pg_roles WHERE rolname = current_user;
```

`homeganizr serve` checks more than this query and refuses to start if its user breaks any rule in the table above, or if the server is older than PostgreSQL 15.

## Mail server

`homeganizr serve` requires a mail server for [[product#Joining and signing in|email confirmation]]. It checks the settings at startup and names those that need attention. Database migrations can run before mail is configured.

| Setting | Required value or default |
|---|---|
| `HOMEGANIZR_PUBLIC_WEB_ORIGIN` | Required. The public HTTPS origin that members can open from an email, such as `https://household.example`. HTTP is supported on loopback for local development. |
| `HOMEGANIZR_SMTP_ADDR` | Required. The SMTP server's host and port. |
| `HOMEGANIZR_SMTP_FROM` | Required. A bare sender address accepted by the SMTP server. |
| `HOMEGANIZR_SMTP_MODE` | Defaults to `starttls` and requires STARTTLS in that mode. Use `tls` for implicit TLS. The plaintext `mailpit` mode requires a loopback HTTP public origin. It accepts a loopback SMTP relay or the local Compose service `mailpit:1025`. |
| `HOMEGANIZR_SMTP_USERNAME` and `HOMEGANIZR_SMTP_PASSWORD` | Optional. Supply both for SMTP authentication over TLS. |
| `HOMEGANIZR_SMTP_TIMEOUT` | Timeout for a delivery attempt, default 10 seconds. |

For development, `mise run db:up` starts Mailpit alongside PostgreSQL and Valkey. `mise run dev` points the app at the catcher. The main checkout uses SMTP port 1025 and inbox port 8025 by default. Linked worktrees get their own `MAILPIT_SMTP_PORT` and `MAILPIT_WEB_PORT` values in the worktree block of `.env`. Open `http://localhost` on the inbox port to read test messages. The browser tests use the local catcher as well.

## Other requirements

| Topic | Requirement |
|---|---|
| Metrics | The metrics address (`HOMEGANIZR_METRICS_ADDR`) must not be reachable from the internet. |
| Logs | The development log collector must not be used in production: it needs access to Docker itself. How logs are collected in production is decided when hosting is chosen. |
| Secrets | All configuration comes from `HOMEGANIZR_*` environment variables. Do not reuse the development passwords from `.env.example` or `compose.yaml`. |
| Sign-in cookie | `HOMEGANIZR_SESSION_COOKIE_SECURE` is on by default. It can be turned off for a loopback HTTP public origin in development. |
| Behind a proxy | Set `HOMEGANIZR_HTTP_TRUSTED_PROXIES` to your proxy's addresses. Without it every visitor appears to come from the proxy, and the limits on wrong sign-in tries and on household creation count them as one. |
| Who may create a household | Anyone who reaches the app, by default. Set `HOMEGANIZR_HOUSEHOLDS_CREATION_OPEN=false` once your household exists if the app is reachable from the internet. `HOMEGANIZR_HOUSEHOLDS_CREATION_LIMIT` (5) and `HOMEGANIZR_HOUSEHOLDS_CREATION_WINDOW` (1h) limit confirmation email requests per network address, `HOMEGANIZR_HOUSEHOLDS_CREATION_NETWORK_LIMIT` (50) per IPv6 /48. |
| On the public internet | Put rate limiting in front of the app. Its own limits slow guessing, but a flood from many addresses can still crowd out real sign-ins, and can fill the counters so that sign-in from new devices waits for the clean-up. Not yet suited to a deployment serving many households for that reason. |
| Invites | An invite link lasts `HOMEGANIZR_INVITES_LIFETIME` (168h). One household can send `HOMEGANIZR_INVITES_HOUSEHOLD_MAIL_LIMIT` (20) invite messages an hour. There is no ceiling per day or across the deployment yet: on a deployment where anyone can create a household, many households together can send invite mail to arbitrary addresses (the mail carries no text of the sender's, only their confirmed address). Close household creation or put rate limiting in front of the app. See [[architecture#Members and invites]]. |
| Sign-in limits | `HOMEGANIZR_SIGN_IN_EMAIL_LIMIT` (50) wrong tries for one email from all addresses within `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` (1h) pause that email. |
| Counter size | Each counter table holds at most `HOMEGANIZR_COUNTERS_MAX_ROWS` (1,000,000) rows. At that ceiling, sign-in from a network or for an email not seen in the last hour is refused with the wait note until the clean-up runs; a warning is logged. `HOMEGANIZR_SIGN_IN_NETWORK_LIMIT` (200) wrong tries an hour pause a whole IPv6 /48. |
| Password checking | `HOMEGANIZR_PASSWORDS_MAX_WAITING` (64) sign-ins may wait their turn, `HOMEGANIZR_PASSWORDS_MAX_PER_ADDRESS` (3) per network address; beyond that the answer is the wait note at once. |
| Migrations and their owner | Always run migrations as the same user: the clean-up function and the policies belong to it. |
| Proxy and `Host` | A proxy in front of the app must pass the `Host` header through unchanged; the check against requests from other sites compares it with the browser's `Origin`. |
| Proxy and live updates | The app keeps one WebSocket open per window on `/api/v1/live`. A proxy in front of the app must forward the upgrade (the `Upgrade` and `Connection` headers, over HTTP/1.1), pass `Origin` through unchanged, and keep an idle connection open for longer than `HOMEGANIZR_LIVE_PING_INTERVAL` (default 30s). Without this the app still works, but changes made elsewhere appear only after a reload. One member may hold `HOMEGANIZR_LIVE_MAX_CONNECTIONS_PER_MEMBER` (10) connections and the instance `HOMEGANIZR_LIVE_MAX_CONNECTIONS` (10000); each open connection's session is checked again every `HOMEGANIZR_LIVE_SESSION_CHECK_INTERVAL` (1m). |
| Clean-up | Expired sessions, expired household confirmations and old counters are removed at startup and every `HOMEGANIZR_SWEEP_INTERVAL` (1h, at least 1m). `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` is at most 1h. |
| Migrations | Safe to run from several places at once; they take a lock. Run them before starting a new version of `serve`. |
