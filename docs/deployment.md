# Homeganizr — deployment

Status: one image serves the API and the web app, and `deploy/` holds a Docker Compose stack for one host. The database roles and SMTP configuration described here are built, and the tests run against the same roles. The stack has been tried on one machine behind a reverse proxy (Nginx) with HTTPS and with a mail server over STARTTLS, both with test certificates. Not yet tried by the team: a real Linux host, a public certificate, other proxies, a real mail provider, a hosted object store, IPv6, and an upgrade from one released version to the next.

## Database users

Use PostgreSQL 15 or later and create the database with UTF-8 encoding. The commands enforce the minimum version. The operator is responsible for the encoding. Use two database roles, neither of them a superuser.

| User | Used by | Must be |
|---|---|---|
| Migration user | `homeganizr migrate` only | The owner of the database, and so of its `public` schema and of every table the migrations create. **Recommended: not a superuser** (owner's decision, 2026-12-12). It needs no other privilege: no migration creates an extension or a role. |
| Application user | `homeganizr serve` | An ordinary user: **not** a superuser, **not** the owner of the database, of a schema or of any table, without the right to create roles or to create objects in the database or its schemas, and not a member of PostgreSQL's built-in roles that write all data, write server files or run server programs. |

The application user can read and write the rows of the tables, and nothing else: it cannot change the schema, and it cannot delete rows of the household, members, places, items or tasks. `serve` checks its role and refuses to start with one that could do more. See [[tenancy#Database roles]].

### Why the migration user should not be a superuser

A server holds one household, so the database does not separate households: there is no row-level security to bypass. The reason is narrower. The migration user owns the schema, and an ordinary owner cannot touch anything else on the database server.

**This is the setup the tests run against.** Every test database, on a developer's machine and in CI, belongs to a migration user that is not a superuser, and is migrated by it ([[tenancy#Database roles]]). A deployment that follows the recommendation runs what was tested.

### Who creates the users

- **Development (Docker):** an init script creates both users and gives the database to the migration user the first time the database container starts. See [[development#Database roles]]. Nothing to do.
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

After `homeganizr migrate up`, this query, run as the application user, must return `f` in both columns:

```sql
SELECT rolsuper, rolcreaterole FROM pg_roles WHERE rolname = current_user;
```

`homeganizr serve` checks more than this query and refuses to start if its user breaks any rule in the table above, or if the server is older than PostgreSQL 15.

Run as the migration user, the same query should return `f` in both columns too. `homeganizr migrate` does not check this: a superuser still works, it is only not what the tests cover.

### One instance

Run one `homeganizr serve` process per database. The mail queues, the turn of the job that brings tasks up to date and the live updates are kept in the memory of that process, and a restart forgets the queued mail. The limits on wrong tries and on mail are counted in Valkey and survive a restart; without Valkey they are in memory too ([[tenancy#Where the counts live]]). Even with Valkey, a second process would count on its own and would not pass live updates to the first.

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
| `valkey` | Valkey, on the internal network only, without a password. It keeps the counts of the limits on sign-in tries, links and mail, so that a restart of the app does not forget them ([[tenancy#Where the counts live]]). It holds nothing else: losing its volume only starts the counts again. |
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
| `HOMEGANIZR_SETUP_CODE` | Optional. The code the first person types to set the household up; see [[#The first start]]. Empty as shipped: the app then makes one and writes it in its log. |
| `HOMEGANIZR_SMTP_ADDR`, `HOMEGANIZR_SMTP_MODE`, `HOMEGANIZR_SMTP_FROM` | Required. See [[#Mail server]]. The mode is `starttls` as shipped. |
| `HOMEGANIZR_SMTP_USERNAME`, `HOMEGANIZR_SMTP_PASSWORD` | Both or neither. |
| `HOMEGANIZR_PICTURES_STORAGE` and the other `HOMEGANIZR_PICTURES_*` values | `disk` as shipped. See [[#Pictures]]. |
| `HOMEGANIZR_VALKEY_URL` | Optional. Where the limits are counted: the Valkey of this stack as shipped (`redis://homeganizr-valkey:6379/0`). Empty: the app counts in its own memory and a restart forgets the counts. Never point two installs at the same Valkey database. |
| `HOMEGANIZR_BACKUP_DIR` | Required. An existing folder on the host, owned by user id 999: `sudo install -d -o 999 -g 999 -m 700 <folder>`. |
| `HOMEGANIZR_BACKUP_TIME` | Required. `HH:MM` in UTC. |
| `HOMEGANIZR_LOG_LEVEL` | Optional: `debug`, `info`, `warn` or `error`. |

The three passwords must differ from each other. Each has at least 32 characters, from letters, digits and `. _ ~ -` only, because they are put into connection addresses. Make each with `openssl rand -hex 32`. Run `chmod 600 .env`. The passwords are used once, when the database volume is first created: to change one later, run `ALTER ROLE ... PASSWORD` in PostgreSQL as the superuser, put the same value in `.env`, and run `docker compose up -d`. The database name and the role names are fixed in the file.

### Start, upgrade, back up, restore

Run every command from `deploy/`.

- **Start.** `cp .env.example .env`, fill in every empty value, then `docker compose up -d`. If the very first start fails, the volume holds nothing yet: correct `.env`, run `docker compose down -v`, and start again. Never run `down -v` on a stack that holds data. Run this stack on its own host or under its own Compose project: it is not meant to share a machine with the repository's development stack. After every `up -d`, run `docker compose ps`: the command reports success even when the app refuses a setting and keeps restarting. `docker compose logs homeganizr` then names the `HOMEGANIZR_` variable that is wrong and what it must be. Then do [[#The first start]].
- **Upgrade.** Set the new `HOMEGANIZR_IMAGE_TAG`. Then `docker compose stop homeganizr`, `docker compose pull`, `docker compose up -d`. Leave `pull` out for an image you built yourself: it fails for an image that was not published. The app is stopped first so that the old version does not run while the migrations change the tables; expect a short interruption. `migrate` refuses a database migrated by a newer version, or by a development version from before the single schema file. If a migration fails, nothing serves, and `docker compose logs migrate` says why. Each migration is applied by itself, so an upgrade that holds several can stop part of the way. Setting the earlier tag back and running `docker compose up -d` works only when none of them succeeded. Once one migration has succeeded, the earlier version refuses the database: going back then needs a backup made before the upgrade, so make one first (`docker compose run --rm backup now`).
- **An install made before the limits moved to Valkey** (version `0.0.5` or earlier) keeps working with its own files: the app counts in memory, as before, and says so once in its log. To keep the counts across restarts, take the new `compose.yaml`, or add `HOMEGANIZR_VALKEY_URL: redis://homeganizr-valkey:6379/0` to the environment of the `homeganizr` service, then `docker compose up -d`.
- **Version `0.0.10` asks for app `0.0.10` or later**, because an older app cannot show the code step of [[product#Two-step sign-in]]. Update the apps of the household first, as for `0.0.7`.
- **Version `0.0.7` asks for app `0.0.7` or later.** A phone or a tablet with an older app shows "update the app" until it is updated ([[frontend#An app too old for the server]]). Update the apps of the household first, or expect that screen. The web app comes with the server and is always the right one.
- **Version `0.0.2` is faulty: do not upgrade to it.** On a database migrated by `0.0.1` its migration changes nothing, and the app then fails when a task is opened. Go from `0.0.1` straight to `0.0.3` or later. A server already moved to `0.0.2` is repaired by the same upgrade. A server first installed with `0.0.2` upgrades normally and keeps what it has.
- **A member locked out of two-step sign-in.** The owner turns it off for another member on House. For the owner, or when nobody can, run in `deploy/`: `docker compose exec homeganizr /homeganizr two-step-off <email>` while the app runs, or `docker compose run --rm homeganizr two-step-off <email>` while it is stopped. The command talks to the database, prints what it did, and ends with 1 when it changed nothing. The member then signs in with their email and password.
- **Back up.** A dump holds the secrets of two-step sign-in as they are, beside the password verifiers: whoever has a dump can make those members' codes. A dump is written every night at `HOMEGANIZR_BACKUP_TIME`, as `homeganizr-<time>.dump`, and the seven newest stay; other files in the folder are left alone. `docker compose run --rm backup now` writes one at once. Each dump is read back. A dump with no household in it counts as failed, and a failed run removes no older dump. So before the household is set up, `backup now` ends with an error, and the service turns unhealthy at its first nightly run. The health shows the nightly runs only: a `backup now` neither sets nor clears it. A dump holds password verifiers: treat the folder as a secret, and copy it off the host.
- **Restore**, into a new, empty stack. First put the dump and its `pictures/` folder in the new stack's backup folder, owned by user id 999 (`sudo chown -R 999:999 <folder>`). Then `docker compose up -d postgres`, then `docker compose --profile restore run --rm restore <file>.dump`, then `docker compose up -d`. The script refuses a database that is not empty.
- **Look into the database.** Use the superuser: `docker compose exec postgres psql -U postgres -d homeganizr`. The migration role works too.

### The first start

A new server has no household and no account. The first person to open the app sets the household up and becomes its owner ([[product#Joining and signing in]]). So that this person is you and not a stranger who found the address first, the setup screen asks for a **setup code**.

- **Leave `HOMEGANIZR_SETUP_CODE` empty** and the app makes a code each time it starts without a household. Read it with `docker compose logs homeganizr`: the line says `this server has no household yet: open the app and enter this setup code`, with the code in `setup_code`. A restart makes a new code.
- **Or choose one** in `HOMEGANIZR_SETUP_CODE`, 12 to 256 characters. The app does not write it in the log, and it must be typed exactly.
- Open the address of `HOMEGANIZR_PUBLIC_WEB_ORIGIN`, type the code, your name, your email and a password. You are signed in at once, and the code stops working for good. You can remove the variable afterwards.
- **Type your email with care.** It is not confirmed by mail, and password reset links are sent to it.
- Wrong codes are slowed down like wrong passwords. Do the setup soon after the first start all the same: until then the setup screen is what everyone who reaches the address sees.

### The reverse proxy

The stack expects a reverse proxy that you run yourself, in Docker on the same host, for example Nginx Proxy Manager, Traefik or Caddy. The app joins that proxy's Docker network and is reachable only through it. Set the proxy up as follows:

- Forward to `http`, host `homeganizr`, port 8080, and serve the public address over HTTPS only. The sign-in cookie is Secure, and the app refuses a public address that is not `https`.
- Forward the WebSocket upgrade on `/api/v1/live` and keep an idle connection open for longer than 30 seconds (some proxies have a switch for WebSocket support). See "Proxy and live updates" in [[#Other requirements]].
- Pass `Host` and `Origin` through unchanged, and add the visitor's address to `X-Forwarded-For`.
- For the app on a phone or a tablet, use a certificate that the phone trusts; one from a public certificate authority is the simple way. An iPhone also accepts an authority of your own once it is installed and fully trusted in Settings. An Android phone does not.
- Pass `/mcp` with its `Authorization` header. Do not put the proxy's own password protection on this address: it would take that header over.
- Pass `/oauth/` and `/.well-known/oauth-*` the same way, without the proxy's own password: an assistant and the member's browser reach them to connect ([[mcp#Connecting with OAuth]]). The server also needs to reach the internet over https, to read the description that some assistants publish about themselves.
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

Every setting in this table except `HOMEGANIZR_PICTURES_DIR` can be set in `.env`, and `.env.example` lists them; the stack keeps the pictures in a volume of its own. So can the limit on changes to places and items, `HOMEGANIZR_PLACES_WRITE_RATE_PER_MINUTE` and `HOMEGANIZR_PLACES_WRITE_BURST` (60 and 20 as shipped, per member). A test keeps the compose file and `.env.example` in step.

The image trusts public certificate authorities only. If your mail server or object store presents a certificate from an authority of your own, mount a bundle that holds it into the `homeganizr` container and name the file in `SSL_CERT_FILE`. `.env` cannot do this. Add a file `compose.override.yaml` beside `compose.yaml`:

```yaml
services:
  homeganizr:
    environment:
      SSL_CERT_FILE: /certs/ca.pem
    volumes:
      - /path/to/bundle.pem:/certs/ca.pem:ro
```

- **On disk.** Nothing to set. The stack's `pictures-volume` service runs once at start so that the volume belongs to the app's user before anything else uses it.
- **In an object store.** Use any store that speaks the S3 protocol, your own or a hosted one. Make the bucket first and keep it private: the app checks this and writes nothing until the check passes. Give it a key that can list, read, write and delete objects, and also list and delete versions if the bucket keeps old versions; otherwise removed pictures stay there. A leftover object named `pictures/.write-check-…` is from that check and is safe to delete.
- **Changing the setting does not move the pictures that exist.**
- **Backup.** With `disk`, each backup run copies the files its dump names into `pictures/` in the backup folder, and a restore puts them back. With `s3`, the backup does not copy them and says so: use what the store offers. A picture removed or replaced while a backup runs can be missing after a restore of that dump; its place or item then shows no picture. A removed picture stays in the backup folder until the last dump that names it is rotated out.
- **Memory.** Decoding pictures can take about 420 MB more at worst.
- **Uploads at once.** A member has two uploads at a time, and one picture is decoded at a time ([[architecture]]).

### Releases

The workflow `.github/workflows/release.yml` builds the image and publishes it to `ghcr.io/homeganizr/homeganizr` when a tag `v*` is pushed: the tag `v1.2.3` gives the image tag `1.2.3`, for `linux/amd64` and `linux/arm64`, with provenance and a list of contents (SBOM). It fails unless the tagged commit is on `main`, and fails if that image tag exists already. It also fails if the tag is lower than the oldest app version the server asks for ([[architecture#HTTP server rules]]). That minimum is built into the server: there is no setting for it. Only the job that pushes has permission to write packages. Its guards live in the workflow file of the tagged commit, so the repository also needs a rule that lets only the owner create version tags ([[workflow#Repository settings]]).

To build the image yourself, from the repository root: `docker build -f backend/Dockerfile --build-arg VERSION=<version> -t ghcr.io/homeganizr/homeganizr:<version> .` Then set `HOMEGANIZR_IMAGE_TAG=<version>`. The stack only takes an image of that name, and `docker compose pull` fails for one that was not published.

To try the stack without a proxy, call `http://homeganizr:8080` from a container on the proxy network, with the `Host` and `Origin` headers of your public address. A browser needs the proxy and HTTPS.

## Demo servers

A demo server lets people try the app on a household that the server makes up, and resets itself ([[product#Demo servers]]). Most operators never need one.

**Demo mode is for the project's own use and is not in the public guide** (owner's decision, 2026-12-31). No page under `guide/` describes it or names its settings; this section and [[tenancy#Demo servers]] are where it is written down.

To set one up: install the stack on another computer than a real household's server (on one computer, a second copy of the stack in another folder is the same Compose project and would use the same volumes), put the settings below in the environment of the `homeganizr` service with a `compose.override.yaml` next to `compose.yaml`, keep `HOMEGANIZR_DEMO_PASSWORD` in `.env`, and run `docker compose up -d`. Demo mode is not in version `0.0.9` or earlier.

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_DEMO_MODE` | empty | `store` or `public`. Empty: a normal server, and the other settings here do nothing. |
| `HOMEGANIZR_DEMO_RESET_INTERVAL` | `24h` | How often everything goes back to how it began; at least `1m`. |
| `HOMEGANIZR_DEMO_OWNER_EMAIL` | required for a demo | The email to sign in as the owner. |
| `HOMEGANIZR_DEMO_MEMBER_EMAIL` | required for a demo | The email to sign in as another member; a different one. |
| `HOMEGANIZR_DEMO_PASSWORD` | required for a demo | The password of both, 10 to 256 characters. Keep it out of any file that is shared. |

- **A separate install with a new, empty database.** There is no first run and no setup code on a demo.
- **Two refusals at start-up**, each with a line in the log and no change to the data:
  - a server with `HOMEGANIZR_DEMO_MODE` does not start on a database that holds a normal household;
  - a server without it does not start on the database of a demo, because anyone may know that sign-in. Turning demo mode off therefore needs a new, empty database.
- **The mail settings are required by the stack but unused**: a demo drops every email with a line in the log.
- **Behind a reverse proxy, set `HOMEGANIZR_HTTP_TRUSTED_PROXIES`** on a `public` demo. Without it every visitor has the proxy's address and shares one set of limits.
- **Wrong sign-in tries** count as on any server. Since visitors share the accounts, one visitor can pause the sign-in for the others for up to an hour; `HOMEGANIZR_SIGN_IN_EMAIL_LIMIT` can be raised.

## Mail server

`homeganizr serve` requires a mail server for invites and [[product#Forgotten password|password reset links]]. It checks the settings at startup and names those that need attention. Database migrations can run before mail is configured.

| Setting | Required value or default |
|---|---|
| `HOMEGANIZR_PUBLIC_WEB_ORIGIN` | Required. The public HTTPS origin that members can open from an email, such as `https://household.example`. HTTP is supported on loopback for local development. |
| `HOMEGANIZR_SMTP_ADDR` | Required. The SMTP server's host and port. |
| `HOMEGANIZR_SMTP_FROM` | Required. A bare sender address accepted by the SMTP server. |
| `HOMEGANIZR_SMTP_MODE` | Defaults to `starttls` and requires STARTTLS in that mode. Use `tls` for implicit TLS. The plaintext `mailpit` mode requires a loopback HTTP public origin. It accepts a loopback SMTP relay or the local Compose service `mailpit:1025`. |
| `HOMEGANIZR_SMTP_USERNAME` and `HOMEGANIZR_SMTP_PASSWORD` | Optional. Supply both for SMTP authentication over TLS. |
| `HOMEGANIZR_SMTP_TIMEOUT` | Timeout for a delivery attempt, default 10 seconds. |

For development, `mise run db:up` starts Mailpit alongside PostgreSQL and Valkey. `mise run dev` points the app at the catcher. The main checkout uses SMTP port 11025 and inbox port 8025 by default. Linked worktrees get their own `MAILPIT_SMTP_PORT` and `MAILPIT_WEB_PORT` values in the worktree block of `.env`. Open `http://localhost` on the inbox port to read test messages. The browser tests use the local catcher as well.

## Other requirements

| Topic | Requirement |
|---|---|
| Metrics | The metrics address (`HOMEGANIZR_METRICS_ADDR`) must not be reachable from the internet. |
| Logs | The development log collector must not be used in production: it needs access to Docker itself. The [[#Running with Docker Compose|production stack]] keeps each service's logs in Docker's own files, five files per service, rotated. |
| PostgreSQL logs | Set both `log_parameter_max_length` and `log_parameter_max_length_on_error` to `0` for application connections. Invite redemption sends the decoded link token as a bound parameter. On managed PostgreSQL, verify the provider applies both settings and leaves bind values out of any additional SQL diagnostics. See [[observability#Logging]]. |
| Secrets | Supply deployment credentials through your configuration. Flags, `HOMEGANIZR_*` variables and an optional `--config` file are described in [[architecture#Go conventions]]. Use credentials reserved for the deployment. |
| Sign-in cookie | `HOMEGANIZR_SESSION_COOKIE_SECURE` is on by default. It can be turned off for a loopback HTTP public origin in development. |
| Behind a proxy | Set `HOMEGANIZR_HTTP_TRUSTED_PROXIES` to your proxy's addresses; with the production stack, see [[#The reverse proxy]] for the choice between the proxy network's subnet and the proxy's own address. Without it every visitor appears to come from the proxy, and the limits on wrong sign-in tries, on wrong setup codes and on [[tenancy#Agent tokens|wrong agent tokens]] count them as one. A proxy must also pass `/mcp` and its `Authorization` header through to the app. |
| Who may set the household up | Whoever has the setup code, once ([[#The first start]]). After that nobody can create a household or an account: members join by invite. |
| On the public internet | Put rate limiting in front of the app. Its own limits slow guessing, but a flood from many addresses can still crowd out real sign-ins by sheer volume. The app's counts are kept in Valkey; without it they are in memory and a restart forgets them ([[tenancy#Where the counts live]]). |
| Invites | An invite link lasts `HOMEGANIZR_INVITES_LIFETIME` (168h). The household can send `HOMEGANIZR_INVITES_HOUSEHOLD_MAIL_LIMIT` (20) invite messages an hour and `HOMEGANIZR_INVITES_HOUSEHOLD_DAILY_MAIL_LIMIT` (30) a day. All three settings are optional. The mail carries no text of the sender's, only the owner's address, which was typed at setup and is not confirmed by mail. See [[tenancy#Members and invites]], "Mail limits". |
| Password reset | A reset link lasts `HOMEGANIZR_PASSWORD_RESETS_LIFETIME` (1h, between 5m and 24h); so does the link that confirms a new email ([[tenancy#Changing the email]]). One address receives at most one reset message a minute and `HOMEGANIZR_PASSWORD_RESETS_RECIPIENT_LIMIT` (5) an hour. One network address may ask `HOMEGANIZR_PASSWORD_RESETS_REQUEST_LIMIT` (5) times an hour and one IPv6 /48 `HOMEGANIZR_PASSWORD_RESETS_REQUEST_NETWORK_LIMIT` (50) times. See [[tenancy#Password reset]]. |
| Sign-in limits | `HOMEGANIZR_SIGN_IN_EMAIL_LIMIT` (50) wrong tries for one email from all addresses within `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` (1h) pause that email. `HOMEGANIZR_SIGN_IN_NETWORK_LIMIT` (200) wrong tries an hour from one IPv6 /48 pause that block. |
| Password checking | The hashing queue covers the first-run setup, sign-in, accepting an invite and choosing a new password from a reset link. `HOMEGANIZR_PASSWORDS_MAX_CONCURRENT` (4) hashes run at once. `HOMEGANIZR_PASSWORDS_MAX_WAITING` defaults to 64 waiting requests and `HOMEGANIZR_PASSWORDS_MAX_PER_ADDRESS` to 3 waiting or in flight per address. |
| Proxy and `Host` | A proxy in front of the app must pass the `Host` header through unchanged; the check against requests from other sites compares it with the browser's `Origin`. |
| Proxy and live updates | The app keeps one WebSocket open per window on `/api/v1/live`. A proxy in front of the app must forward the upgrade (the `Upgrade` and `Connection` headers, over HTTP/1.1), pass `Origin` through unchanged, and keep an idle connection open for longer than `HOMEGANIZR_LIVE_PING_INTERVAL` (default 30s). Without this the app still works, but changes made elsewhere appear only after a reload. One member may hold `HOMEGANIZR_LIVE_MAX_CONNECTIONS_PER_MEMBER` (10) connections (on a `public` demo at least 500, with 20 for one client address or one IPv6 /48 block: [[#Demo servers]]); each open connection's session is checked again every `HOMEGANIZR_LIVE_SESSION_CHECK_INTERVAL` (1m). |
| Agent token limits | `HOMEGANIZR_AGENT_TOKENS_FAILURE_LIMIT` (20) wrong tokens an hour from one address and `HOMEGANIZR_AGENT_TOKENS_FAILURE_NETWORK_LIMIT` (200) from one IPv6 /48 before a wrong token is asked to wait, wrong codes and tokens of a connecting assistant counted with them; `HOMEGANIZR_AGENT_TOKENS_CREATION_LIMIT` (50) tokens a member may create in 30 days, and as many connections of assistants, counted apart; `HOMEGANIZR_AGENT_TOKENS_WRITE_RATE_PER_MINUTE` (10) and `HOMEGANIZR_AGENT_TOKENS_WRITE_BURST` (5) for a member's changes to tokens and limits. See [[tenancy#Agent tokens]]. |
| Clean-up | Expired sessions, expired password reset links, set-ups and waiting sign-ins of two-step sign-in that have run out, approvals of an assistant that have run out, and devices unused for 90 days are removed at startup and every `HOMEGANIZR_SWEEP_INTERVAL` (1h, at least 1m). `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` is at most 1h. |
| Migrations | Run `homeganizr migrate up` before starting a new version of `serve`. `migrate` refuses a database that another version migrated further than it knows. An advisory lock serializes concurrent runs. A migration gives up after five seconds waiting for a table lock. |

The database operator sets `log_parameter_max_length` for the application role or database using an administrative role with permission to change it. Verify both logging settings from an application connection with `SHOW log_parameter_max_length` and `SHOW log_parameter_max_length_on_error`.

## Known limits

Removing a member, or a member deleting their account, erases their name, email and other personal data from the live database ([[tenancy#Members and invites]]). Some places can still name the person. Text that members typed in tasks, steps, places or items stays. An invite still waiting at an address they had before a change of email stays until the owner withdraws it. A withdrawn invite's name and email stay in its marked row until the next removal of a member. A backup made earlier still holds everything, and restoring it makes the person a member again. PostgreSQL's own log can quote a failing row.

There is no way back to an earlier schema that keeps the data. The down step of the first migration drops every table, and with them all the data; the down step of the second drops the items of every task. After an upgrade, an earlier version refuses the database. Back up before an upgrade, and restore the backup to go back.

A reverse proxy's access log holds the address of each request. One address of the places feature carries text a member typed: the search (`/api/v1/search?q=`), so the log records what members search for. The others, the paging cursor included, carry identifiers only. Treat the proxy's logs as household data, or leave the query string out of them.
