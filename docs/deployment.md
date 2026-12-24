# Homeganizr — deployment

Status: one image serves the API and the web app, and `deploy/` holds a Docker Compose stack for one host. The database roles and SMTP configuration described here are built, and the tests run against the same roles. The stack has been tried on one machine behind a reverse proxy (Nginx) with HTTPS and with a mail server over STARTTLS, both with test certificates. Not yet tried by the team: a real Linux host, a public certificate, other proxies, a real mail provider, a hosted object store, IPv6, and an upgrade from one released version to the next.

## Database users

Use PostgreSQL 15 or later and create the database with UTF-8 encoding. The commands enforce the minimum version. The operator is responsible for the encoding. Use two database roles, neither of them a superuser.

| User | Used by | Must be |
|---|---|---|
| Migration user | `homeganizr migrate` only | The owner of the database, and so of its `public` schema and of every table and function the migrations create. **Recommended: not a superuser and without the right to bypass row-level security** (owner's decision, 2026-12-12). It needs no other privilege: no migration creates an extension or a role. |
| Application user | `homeganizr serve` | An ordinary user: **not** a superuser, **not** the owner of the database, of a schema or of any table, without the right to bypass row-level security, to create roles or databases, to replicate, or to create objects in the database or its schemas, and not a member of PostgreSQL's built-in all-data, maintenance, monitoring or server-file roles. |

Forced row-level security filters household data, including in queries run by a table owner. Superusers and roles with `BYPASSRLS` bypass that policy. An owner can change the policy itself. `serve` checks the application role and refuses privileges that would let it undermine isolation. See [[tenancy#Households and tenancy]].

### Why the migration user should not be a superuser

The migrations create functions that run with their owner's rights. Some of them rely on policies written for the owner: the clean-up of expired sessions, confirmations and password reset links, the search for households whose tasks need rolling forward, and the functions that create, use and retire password reset links and remove a member ([[tenancy#The roles in tests and development]] has the list). When the owner is an ordinary role, PostgreSQL applies those policies, and the functions can do exactly what they allow. When the owner is a superuser, PostgreSQL skips every policy, and a mistake in one goes unnoticed.

**This is the setup the tests run against.** Every test database, on a developer's machine and in CI, belongs to a migration user that is not a superuser, and is migrated by it ([[tenancy#The roles in tests and development]]). A deployment that follows the recommendation runs what was tested. A deployment whose migration user is a superuser runs a combination no test covers: it works today, since the policies are in place, but nothing would show a policy that is missing there.

### Who creates the users

- **Development (Docker):** an init script creates both users and gives the database to the migration user the first time the database container starts. `mise run db:up` repeats both steps on every start, so an older database follows; see [[development#Database roles]]. Nothing to do.
- **Everywhere else:** the operator creates both by hand, once, before the first `homeganizr migrate`. Migrations create no role. They grant the application user its rights on each table, and stop with a clear message if it does not exist.

### Creating them by hand

Run as the database admin, replacing the names, passwords and database name with your own. The admin is needed for these statements only:

```sql
CREATE ROLE homeganizr_owner
  LOGIN
  NOSUPERUSER
  NOCREATEDB
  NOCREATEROLE
  NOBYPASSRLS
  NOREPLICATION
  PASSWORD 'choose-a-strong-password';

CREATE DATABASE homeganizr OWNER homeganizr_owner ENCODING 'UTF8';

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
| `HOMEGANIZR_MIGRATE_DATABASE_URL` | Connection string of the migration user. Not the admin's. |
| `HOMEGANIZR_DATABASE_URL` | Connection string of the application user |
| `HOMEGANIZR_MIGRATE_APP_ROLE` | The application user's name, if it is not `homeganizr_app`. Migrations grant this user its rights. |

### Checking it

After `homeganizr migrate up`, this query, run as the application user, must return `f` in every column:

```sql
SELECT rolsuper, rolbypassrls, rolcreaterole, rolcreatedb, rolreplication FROM pg_roles WHERE rolname = current_user;
```

`homeganizr serve` checks more than this query and refuses to start if its user breaks any rule in the table above, or if the server is older than PostgreSQL 15.

Run as the migration user, the same query should return `f` in every column too. `homeganizr migrate` does not check this: a superuser still works, it is only not what the tests cover.

### A database that already belongs to a superuser

A deployment migrated by the admin user keeps working. To move it to an ordinary migration user, back the database up, stop `serve`, and as the admin:

1. Create the migration user as above. Start the admin's session with `SET search_path = pg_catalog, pg_temp;`, so that nothing in `public` can stand in for a built-in function while the admin is connected, and write every name in steps 2 and 3 with its schema (`public.tasks`): with that search path a bare table name is not found.
2. Give it the database, the `public` schema, and every table, sequence, function and type in that schema (`ALTER … OWNER TO`). Do not use `REASSIGN OWNED`: the admin also owns the server's own databases.
3. Re-point the policies that name the admin. The policies for the owner's functions were created `TO CURRENT_USER`, and PostgreSQL stored the role that ran the migration, so each must be changed with `ALTER POLICY … TO` the new user. `SELECT policyname, tablename, roles FROM pg_policies` lists them.
4. Point `HOMEGANIZR_MIGRATE_DATABASE_URL` at the new user and run `homeganizr migrate status`.

From then on, do not change rows in that database as the admin. A trigger belongs to the table's owner but runs with the rights of whoever writes the row, so the admin's write would run the migration user's code as a superuser, whatever the search path. Make manual data changes as the migration user or with a role kept for that.

`ops/postgres/handover.sql` does steps 2 and 3 in one transaction for the development database, reading the objects from the catalog. It is written for development and is run there on every start; read it before using it elsewhere. [[development#Database roles]] lists what it moves and what it leaves. Everything the migrations create is among what it moves.

### Members the email migration could not move

The migration that puts every stored email into one form ([[tenancy#The stored form of an email]]) never stops for a row. It stops, before changing anything, only when the database is not in UTF-8.

Two kinds of member keep their old address and can no longer sign in: a member whose address becomes the same as another member's, and a member whose address the app no longer accepts. For each, the migration log has one warning with the member's id, the reason and, for the first kind, the id of the member who kept the address. It never shows an address. Read the log after the upgrade.

To let such a member back in, agree on an address with them and set it as the migration user. Write the address the way the app stores it: small letters only, typed plainly, with no full-width letters, no `xn--` domain and no invisible characters, and not in use by another member. An ordinary address such as `kim@example.org` is always in that form. The database refuses some other spellings but not all of them, and a member whose address is not in that form still cannot sign in.

```sql
BEGIN;
ALTER TABLE public.credentials NO FORCE ROW LEVEL SECURITY;
UPDATE public.credentials SET email = '<new address>' WHERE member_id = '<member id>' AND retired_at IS NULL;
ALTER TABLE public.credentials FORCE ROW LEVEL SECURITY;
COMMIT;
```

The member then signs in with that address and their password, or asks for a new password. A household's owner can also remove such a member in the app and invite them again. When the member is the owner, the statement above is the only way back. A link to choose a new password that such a member received before the upgrade no longer works.

Stop the old version of the app before the upgrade: once the migration has run, an old version that tries to store an address in an old form is refused by the database.

## Running with Docker Compose

The folder `deploy/` runs Homeganizr on one host that has Docker. The image holds the API and the web app, so one address serves both. The stack holds no proxy and no TLS: your own reverse proxy stands in front of it ([[#The reverse proxy]]). It also holds no mail server ([[#Mail server]]), no metrics and no log collection.

```mermaid
flowchart LR
    Browser[Browser or agent] -- HTTPS --> Proxy[Your reverse proxy]
    subgraph Proxy network, exists already
        Proxy -- HTTP 8080 --> App[homeganizr]
    end
    subgraph Internal network
        App --> PG[(postgres)]
        App --> VK[(valkey)]
        Migrate[migrate, one run] --> PG
        Backup[backup, nightly] --> PG
    end
    Backup --> Dir[Backup folder on the host]
    App -- SMTP --> Mail[Your mail server]
```

| File | What it is |
|---|---|
| `deploy/compose.yaml` | The stack. |
| `deploy/.env.example` | Every setting, with its explanation. Copy it to `deploy/.env`, which git ignores. |
| `deploy/postgres/init/10-roles.sh` | Creates the two database roles of [[#Database users]], once, on an empty volume. |
| `deploy/scripts/preflight.sh` | Checks the settings before anything starts. |
| `deploy/scripts/backup.sh`, `deploy/scripts/restore.sh` | The nightly dump and the restore. |

| Service | What it does |
|---|---|
| `preflight` | One run. Checks the passwords, the trusted proxies and the backup folder. Every other service waits for it. |
| `postgres` | PostgreSQL 18, on the internal network only. Its health check also confirms that the database and both roles exist. |
| `valkey` | Valkey, on the internal network only, without a password. The app does not use it yet. |
| `migrate` | One run of `homeganizr migrate up` as the migration role, on every `docker compose up`. The app starts only when it ends well. |
| `homeganizr` | The app, on the internal network and on the proxy's network. It publishes no port on the host. |
| `backup` | A `pg_dump` every night. |
| `restore` | Runs only when asked, under the `restore` profile. |

### Settings

A setting left empty in `.env.example` is required: `docker compose` stops and names it. There is no default password anywhere.

| Setting | Meaning |
|---|---|
| `HOMEGANIZR_IMAGE_TAG` | Required. The released version to run, such as `1.2.3`. There is no `latest`: an upgrade is a change you make here. |
| `POSTGRES_PASSWORD` | Required. The password of the bootstrap superuser `postgres`, used only by the backup and the restore. |
| `POSTGRES_OWNER_PASSWORD` | Required. The password of the migration role `homeganizr_owner`. |
| `POSTGRES_APP_PASSWORD` | Required. The password of the application role `homeganizr_app`. |
| `HOMEGANIZR_PROXY_NETWORK` | Required. The name of the Docker network your reverse proxy is on (`docker network ls`). It must exist already. |
| `HOMEGANIZR_HTTP_TRUSTED_PROXIES` | Required. Which addresses are your proxy; see [[#The reverse proxy]]. |
| `HOMEGANIZR_PUBLIC_WEB_ORIGIN` | Required. The address people open, `https` and no path, such as `https://household.example`. It is the address in the emails. |
| `HOMEGANIZR_SESSION_COOKIE_SECURE` | `true`. Leave it. |
| `HOMEGANIZR_HOUSEHOLDS_CREATION_OPEN` | `true` as shipped. Set it to `false` once your household exists if the app can be reached from the internet. Invites keep working. |
| `HOMEGANIZR_SMTP_ADDR`, `HOMEGANIZR_SMTP_MODE`, `HOMEGANIZR_SMTP_FROM` | Required. See [[#Mail server]]. The mode is `starttls` as shipped. |
| `HOMEGANIZR_SMTP_USERNAME`, `HOMEGANIZR_SMTP_PASSWORD` | Both or neither. |
| `HOMEGANIZR_PICTURES_STORAGE` and the other `HOMEGANIZR_PICTURES_*` values | `disk` as shipped. See [[#Pictures]]. |
| `HOMEGANIZR_BACKUP_DIR` | Required. An existing folder on the host, owned by user id 999: `sudo install -d -o 999 -g 999 -m 700 <folder>`. |
| `HOMEGANIZR_BACKUP_TIME` | Required. `HH:MM` in UTC. |
| `HOMEGANIZR_LOG_LEVEL` | Optional: `debug`, `info`, `warn` or `error`. |

The three passwords must differ from each other. Each has at least 32 characters, from letters, digits and `. _ ~ -` only, because they are put into connection addresses. Make each with `openssl rand -hex 32`. Run `chmod 600 .env`. The passwords are used once, when the database volume is first created: to change one later, run `ALTER ROLE ... PASSWORD` in PostgreSQL as the superuser, put the same value in `.env`, and run `docker compose up -d`. The database name and the role names are fixed in the file.

### Start, upgrade, back up, restore

Run every command from `deploy/`.

- **Start.** `cp .env.example .env`, fill in every empty value, then `docker compose up -d`. If the very first start fails, the volume holds nothing yet: correct `.env`, run `docker compose down -v`, and start again. Never run `down -v` on a stack that holds data. After every `up -d`, run `docker compose ps`: the command reports success even when the app refuses a setting and keeps restarting. `docker compose logs homeganizr` then names the `HOMEGANIZR_` variable that is wrong and what it must be.
- **Upgrade.** Set the new `HOMEGANIZR_IMAGE_TAG`. Then `docker compose stop homeganizr`, `docker compose pull`, `docker compose up -d`. The app is stopped first so that the old version does not run while the migrations change the tables; expect a short interruption. If the migration fails, nothing serves: set the earlier tag back and run `docker compose up -d`.
- **Back up.** A dump is written every night at `HOMEGANIZR_BACKUP_TIME`, as `homeganizr-<time>.dump`, and the seven newest stay; other files in the folder are left alone. `docker compose run --rm backup now` writes one at once. Each dump is read back. A dump with no household in it counts as failed, and a failed run removes no older dump, so a stack with no household yet shows the backup as unhealthy until the first household exists. A dump holds password verifiers: treat the folder as a secret, and copy it off the host.
- **Restore**, into a new, empty stack: `docker compose up -d postgres`, then `docker compose --profile restore run --rm restore <file>.dump`, then `docker compose up -d`. The script refuses a database that is not empty.
- **Look into the database.** Use the superuser: `docker compose exec postgres psql -U postgres -d homeganizr`. The migration role sees no household rows, because row-level security is forced ([[tenancy#Households and tenancy]]).

### The reverse proxy

The stack expects a reverse proxy that you run yourself, in Docker on the same host, for example Nginx Proxy Manager, Traefik or Caddy. The app joins that proxy's Docker network and is reachable only through it. Set the proxy up as follows:

- Forward to `http`, host `homeganizr`, port 8080, and serve the public address over HTTPS only. The sign-in cookie is Secure, and the app refuses a public address that is not `https`.
- Forward the WebSocket upgrade on `/api/v1/live` and keep an idle connection open for longer than 30 seconds (some proxies have a switch for WebSocket support). See "Proxy and live updates" in [[#Other requirements]].
- Pass `Host` and `Origin` through unchanged, and add the visitor's address to `X-Forwarded-For`.
- For the app on a phone or a tablet, use a certificate that the phone trusts; one from a public certificate authority is the simple way. An iPhone also accepts an authority of your own once it is installed and fully trusted in Settings. An Android phone does not.
- Pass `/mcp` with its `Authorization` header. Do not put the proxy's own password protection on this address: it would take that header over.
- Make sure the proxy sees each visitor's real address. If it sees one gateway address for everyone, the app's limits count every visitor as one.
- Turn on gzip or Brotli compression: the app sends its files uncompressed, and the first visit is about 3.9 MB compressed and far more without. Include `text/javascript`, `application/wasm`, `application/json` and `font/ttf` in the compressed types; many proxies leave some of them out.
- Pass `ETag`, `If-None-Match` and `Content-Security-Policy` through unchanged, and add no cache rule and no second policy of your own for the app's files: the server sets both ([[architecture]]). With them a second visit transfers a few kilobytes.
- Allow request bodies of about 11 MB and requests that last up to 3 minutes on the picture addresses (`/api/v1/places/…/picture`, `/api/v1/items/…/picture`). Many proxies stop at 1 MB unless told otherwise; the member is then told that the server did not accept a picture this large, and is not offered a retry. A proxy that buffers request bodies writes picture content to its temporary files: keep them on the host's own disk, readable by the proxy only.
- Keep on the proxy's network only the proxy and the containers it serves.

With Nginx, as one example, these are `client_max_body_size 11m`, HTTP/1.1 to the app with the `Upgrade` and `Connection` headers, `Host $http_host` and `X-Forwarded-For $proxy_add_x_forwarded_for`. In the team's trial the proxy's default timeouts were enough for a picture near 10 MB on a fast link; a slow link needs the 3 minutes.

`HOMEGANIZR_HTTP_TRUSTED_PROXIES` names the addresses whose `X-Forwarded-For` header the app believes. Two choices:

| Value | How to find it | Trade-off |
|---|---|---|
| The proxy network's subnet | `docker network inspect <network> --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}'` | Stays right when the proxy container is created again. Every container on that network could then set a visitor's address, which is why only the proxy and what it serves belong there. |
| The proxy container's own address | `docker inspect <proxy container> --format '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}'` | Narrowest. It can change when the proxy container is created again; until you update it, every visitor looks like the proxy. |

The start check refuses an empty value, a range wider than /16 (IPv4) or /48 (IPv6), and anything that is not an address. If the network has an IPv6 subnet too, give both, separated by a comma. Two copies of the stack cannot share one proxy network, because the app's name on it is fixed.

### Pictures

Members can add pictures to places and items ([[places#Pictures]]). The app keeps its own reduced copies and serves them itself.

| Setting | As shipped | Meaning |
|---|---|---|
| `HOMEGANIZR_PICTURES_STORAGE` | `disk` | `disk` or `s3` |
| `HOMEGANIZR_PICTURES_DIR` | `/data/pictures` in the image | The folder, for `disk`. The stack mounts the volume `pictures` there |
| `HOMEGANIZR_PICTURES_MAX_PER_HOUSEHOLD` | 5000 | A picture takes a few hundred kilobytes |
| `HOMEGANIZR_PICTURES_UPLOAD_RATE_PER_MINUTE`, `HOMEGANIZR_PICTURES_UPLOAD_BURST` | 10, 10 | Per member |
| `HOMEGANIZR_PICTURES_S3_ENDPOINT`, `_BUCKET`, `_ACCESS_KEY_ID`, `_SECRET_ACCESS_KEY` | empty | For `s3` |
| `HOMEGANIZR_PICTURES_S3_REGION`, `_PATH_STYLE` | `us-east-1`, `true` | For `s3` |
| `HOMEGANIZR_HTTP_UPLOAD_TIMEOUT` | 3m | The longest an upload may take |

Every setting in this table can be set in `.env`, and `.env.example` lists them. So can the limit on changes to places and items, `HOMEGANIZR_PLACES_WRITE_RATE_PER_MINUTE` and `HOMEGANIZR_PLACES_WRITE_BURST` (60 and 20 as shipped, per member). A test keeps the compose file and `.env.example` in step.

The image trusts public certificate authorities only. If your mail server or object store presents a certificate from an authority of your own, mount a bundle that holds it into the `homeganizr` container and name the file in `SSL_CERT_FILE`.

- **On disk.** Nothing to set. The stack's `pictures-volume` service runs once at start so that the volume belongs to the app's user before anything else uses it.
- **In an object store.** Use any store that speaks the S3 protocol, your own or a hosted one. Make the bucket first and keep it private: the app checks this and writes nothing until the check passes. Give it a key that can list, read, write and delete objects, and also list and delete versions if the bucket keeps old versions; otherwise removed pictures stay there. A leftover object named `pictures/.write-check-…` is from that check and is safe to delete.
- **Changing the setting does not move the pictures that exist.**
- **Backup.** With `disk`, each backup run copies the files its dump names into `pictures/` in the backup folder, and a restore puts them back. With `s3`, the backup does not copy them and says so: use what the store offers. A picture removed or replaced while a backup runs can be missing after a restore of that dump; its place or item then shows no picture. A removed picture stays in the backup folder until the last dump that names it is rotated out.
- **Memory.** Decoding pictures can take about 420 MB more at worst.
- **The proxy's addresses must be right** ([[#The reverse proxy]]). Uploads share a small number of places per client address; if the app sees the proxy's address for everyone, all members share the same few.
- **A known limit.** Someone who signs in from many separate networks at once can crowd out other people's uploads for a while, with little traffic. Sign-in is required, so on an instance where anyone can create a household, put rate limiting in front of the app, as [[#Other requirements]] says.
- **Going back.** Stop the app before running the pictures migration down. It refuses while a picture or a queued erasure remains.

### Releases

The workflow `.github/workflows/release.yml` builds the image and publishes it to `ghcr.io/homeganizr/homeganizr` when a tag `v*` is pushed: the tag `v1.2.3` gives the image tag `1.2.3`, for `linux/amd64` and `linux/arm64`, with provenance and a list of contents (SBOM). It fails unless the tagged commit is on `main`, and fails if that image tag exists already. Only the job that pushes has permission to write packages. Its guards live in the workflow file of the tagged commit, so the repository also needs a rule that lets only the owner create version tags ([[workflow#Repository settings]]).

To build the image yourself, from the repository root: `docker build -f backend/Dockerfile --build-arg VERSION=<version> .`

## Mail server

`homeganizr serve` requires a mail server for [[product#Joining and signing in|email confirmation]], invites and [[product#Forgotten password|password reset links]]. It checks the settings at startup and names those that need attention. Database migrations can run before mail is configured.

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
| Logs | The development log collector must not be used in production: it needs access to Docker itself. The [[#Running with Docker Compose|production stack]] keeps each service's logs in Docker's own files, five files per service, rotated. |
| PostgreSQL logs | Set both `log_parameter_max_length` and `log_parameter_max_length_on_error` to `0` for application connections. Invite redemption sends the decoded link token as a bound parameter. On managed PostgreSQL, verify the provider applies both settings and leaves bind values out of any additional SQL diagnostics. See [[observability#Logging]]. |
| Secrets | Supply deployment credentials through your configuration. Flags, `HOMEGANIZR_*` variables and an optional `--config` file are described in [[architecture#Go conventions]]. Use credentials reserved for the deployment. |
| Sign-in cookie | `HOMEGANIZR_SESSION_COOKIE_SECURE` is on by default. It can be turned off for a loopback HTTP public origin in development. |
| Behind a proxy | Set `HOMEGANIZR_HTTP_TRUSTED_PROXIES` to your proxy's addresses; with the production stack, see [[#The reverse proxy]] for the choice between the proxy network's subnet and the proxy's own address. Without it every visitor appears to come from the proxy, and the limits on wrong sign-in tries, on household creation and on [[tenancy#Agent tokens|wrong agent tokens]] count them as one. A proxy must also pass `/mcp` and its `Authorization` header through to the app. |
| Who may create a household | Anyone who reaches the app, by default. Set `HOMEGANIZR_HOUSEHOLDS_CREATION_OPEN=false` once your household exists if the app is reachable from the internet. `HOMEGANIZR_HOUSEHOLDS_CREATION_LIMIT` (5) and `HOMEGANIZR_HOUSEHOLDS_CREATION_WINDOW` (1h) limit confirmation email requests per network address, `HOMEGANIZR_HOUSEHOLDS_CREATION_NETWORK_LIMIT` (50) per IPv6 /48. |
| On the public internet | Put rate limiting in front of the app. Its own limits slow guessing, but a flood from many addresses can still crowd out real sign-ins by sheer volume. Filling the counters no longer keeps anyone out: a full counter table makes room, and the counts that protect a member are never the ones thrown away ([[tenancy#What is evicted at the ceiling]]). During such a flood the limits per address are forgotten early, so the confirmation mail the app sends to unconfirmed addresses is bounded by the request rate only: that volume is what the rate limiting in front is for. Invite mail keeps its bound during such a flood: the counters for a household and for the deployment are never thrown away while they count (see "Invites" below). |
| Invites | An invite link lasts `HOMEGANIZR_INVITES_LIFETIME` (168h). One household can send `HOMEGANIZR_INVITES_HOUSEHOLD_MAIL_LIMIT` (20) invite messages an hour and `HOMEGANIZR_INVITES_HOUSEHOLD_DAILY_MAIL_LIMIT` (30) a day. All households together can send `HOMEGANIZR_INVITES_DEPLOYMENT_MAIL_LIMIT` (100) an hour, which is at most 2,500 in any 24 hours, however many households exist. All three settings are optional. The mail carries no text of the sender's, only their confirmed address. **What remains:** on a deployment where anyone can create a household, many households together can use up the deployment's hour, and nobody's invite is then sent until that hour is over, at most 60 minutes. About 80 households, created once, can do that again at the start of every hour, every day, because each household's day starts again. The app logs `invite mail paused: the deployment's hourly limit is reached` at Warn when it happens. Closing household creation stops new households only; to end the pause, remove the households that send (the `household_id` of the `member invited` and `invite sent again` log lines at that time), in the database. If your deployment has many real households, raise the deployment limit: the bound on mail rises with it. If you raise the household limits, keep the deployment limit well above them, or one household can pause everyone; the app warns at startup when a household's hour and day limits both reach the deployment limit. See [[tenancy#Members and invites]], "Mail limits" and "Fairness". |
| Password reset | A reset link lasts `HOMEGANIZR_PASSWORD_RESETS_LIFETIME` (1h, between 5m and 24h). One address receives at most one reset message a minute and `HOMEGANIZR_PASSWORD_RESETS_RECIPIENT_LIMIT` (5) an hour. One network address may ask `HOMEGANIZR_PASSWORD_RESETS_REQUEST_LIMIT` (5) times an hour and one IPv6 /48 `HOMEGANIZR_PASSWORD_RESETS_REQUEST_NETWORK_LIMIT` (50) times. See [[tenancy#Password reset]]. |
| Sign-in limits | `HOMEGANIZR_SIGN_IN_EMAIL_LIMIT` (50) wrong tries for one email from all addresses within `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` (1h) pause that email. |
| Counter size | `HOMEGANIZR_COUNTERS_MAX_ROWS` (1,000,000) applies to the sign-in counters as a whole and to each of the seven other flows on its own (household creation and confirmation, invite mail, joining, asking for and using a password reset, failed agent tokens). Once a flow's cached row count reaches it, a request of that flow that needs a new counter row first evicts old rows of the same flow: those that count nothing any more, then the oldest. The sign-in counter of a member's email, a household's invite mail counters and the counter of a live link are never evicted while they still count something. A request gets the wait response only if no room could be made; the other flows are untouched. Room cannot be made quickly while a long transaction or a `pg_dump` holds an old snapshot during a flood, so keep those short on a deployment under attack. Concurrent requests can exceed the threshold briefly. Worst case on disk, every flow full at once: about 200 MB for sign-in plus about 1.4 GB for the others. The Warn line names the flow (`namespace`) and says whether room is being made or requests are refused. Upgrading builds four indexes on the counter tables without locking them; that migration waits for transactions already open, gives up if one stays open for more than five seconds, and is safe to run again. See [[tenancy#The ceiling of each flow]] and [[tenancy#What is evicted at the ceiling]]. |
| Password checking | The hashing queue covers sign-in, household signup and confirmation, accepting an invite and choosing a new password from a reset link. `HOMEGANIZR_PASSWORDS_MAX_WAITING` defaults to 64 waiting requests and `HOMEGANIZR_PASSWORDS_MAX_PER_ADDRESS` to 3 waiting or in flight per address. |
| Proxy and `Host` | A proxy in front of the app must pass the `Host` header through unchanged; the check against requests from other sites compares it with the browser's `Origin`. |
| Proxy and live updates | The app keeps one WebSocket open per window on `/api/v1/live`. A proxy in front of the app must forward the upgrade (the `Upgrade` and `Connection` headers, over HTTP/1.1), pass `Origin` through unchanged, and keep an idle connection open for longer than `HOMEGANIZR_LIVE_PING_INTERVAL` (default 30s). Without this the app still works, but changes made elsewhere appear only after a reload. One member may hold `HOMEGANIZR_LIVE_MAX_CONNECTIONS_PER_MEMBER` (10) connections and the instance `HOMEGANIZR_LIVE_MAX_CONNECTIONS` (10000); each open connection's session is checked again every `HOMEGANIZR_LIVE_SESSION_CHECK_INTERVAL` (1m). |
| Agent token limits | `HOMEGANIZR_AGENT_TOKENS_FAILURE_LIMIT` (20) wrong tokens an hour from one address and `HOMEGANIZR_AGENT_TOKENS_FAILURE_NETWORK_LIMIT` (200) from one IPv6 /48 before a wrong token is asked to wait; `HOMEGANIZR_AGENT_TOKENS_CREATION_LIMIT` (50) tokens a member may create in 30 days; `HOMEGANIZR_AGENT_TOKENS_WRITE_RATE_PER_MINUTE` (10) and `HOMEGANIZR_AGENT_TOKENS_WRITE_BURST` (5) for a member's changes to tokens and limits. See [[tenancy#Agent tokens]]. |
| Clean-up | Expired sessions, expired household confirmations, expired password reset links and old counters are removed at startup and every `HOMEGANIZR_SWEEP_INTERVAL` (1h, at least 1m). `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` is at most 1h. |
| Migrations | Use the same migration role for each run: the policies for the owner's functions name the role that ran the migration that created them. Run it before starting a new version of `serve`. An advisory lock serializes concurrent runs. A migration gives up after five seconds waiting for a table lock. |

The database operator sets `log_parameter_max_length` for the application role or database using an administrative role with permission to change it. Verify both logging settings from an application connection with `SHOW log_parameter_max_length` and `SHOW log_parameter_max_length_on_error`.

## Known limits

A removed member's name and email and a withdrawn invite's name and email stay in the database under the [[product#Principles|deletion rule]]. They disappear from the app and are unavailable to agents. Removing a member clears their password verifier from the live database. How to erase a person's retained data on request is an open question for a real deployment. See [[tenancy#Members and invites]].

Drain application readers and writers before applying or rolling back the migration that adds soft deletion to rooms, members and invites. Adding the stored room-position key rewrites the rooms table (named `places` since the tree of places) under an exclusive lock. Allow time and disk space for the rewrite in the maintenance window. Rollback works while the affected tables contain only current rows. Once there is a retained deletion record, retired credential or token for a removed member, the migration refuses the downgrade and leaves the data and schema in place. The older schema cannot represent those records.

The migration that lets a device be the phone app has a down step that forgets only the word for the app: such a device then reads "A browser on iOS" or "A browser on Android"; it stays signed in and remembered. Stop the new version before you run that down step.

Stop the app before the migration that turns rooms into [[places|places]], too: it renames the table and the agent tools. Its down step refuses while any place, a deleted one included, is deeper than a room, with the message "places rollback would lose places deeper than a room". The down step of the items migration drops the `items` table, so every item is lost.

A reverse proxy's access log holds the address of each request. One address of the places feature carries text a member typed: the search (`/api/v1/search?q=`), so the log records what members search for. The others, the paging cursor included, carry identifiers only. Treat the proxy's logs as household data, or leave the query string out of them.
