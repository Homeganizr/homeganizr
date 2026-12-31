---
title: Settings
summary: Every setting of the server, with its default.
weight: 6
---

# Settings

You set settings in `deploy/.env`. Then run `docker compose up -d`. A duration is written like `30s`, `5m` or `1h`.

Put a value that holds `$` or `#` in single quotes.

## Settings of the stack

These are read by Docker Compose and its helper programs. "Required" means that the stack does not start without a value.

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_IMAGE_TAG` | Required | The release to run, such as `1.2.3`. There is no `latest`. |
| `POSTGRES_PASSWORD` | Required | Password of the database administrator. The backup and restore use it. |
| `POSTGRES_OWNER_PASSWORD` | Required | Password of the database user that changes the tables during upgrades. |
| `POSTGRES_APP_PASSWORD` | Required | Password of the database user of the app. |
| `HOMEGANIZR_PROXY_NETWORK` | Required | Docker network of your reverse proxy. |
| `HOMEGANIZR_BACKUP_DIR` | Required | Folder on your computer for backups. |
| `HOMEGANIZR_BACKUP_TIME` | Required, `03:30` in the example | Time of the nightly backup, `HH:MM` in UTC. |

The three passwords must be different, at least 32 characters long, and use only letters, digits and `. _ ~ -`. The database uses them when it first starts. To change one later, change it in PostgreSQL with `ALTER ROLE ... PASSWORD` as the administrator, then in `.env`, then run `docker compose up -d`.

## Address and first run

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_PUBLIC_WEB_ORIGIN` | Required | Public address, `https`, with no path. |
| `HOMEGANIZR_HTTP_TRUSTED_PROXIES` | Required in the stack | Addresses of your proxy. See [Reverse proxy](reverse-proxy.md). |
| `HOMEGANIZR_SESSION_COOKIE_SECURE` | `true` | Send the sign-in cookie over HTTPS only. Leave it. |
| `HOMEGANIZR_SETUP_CODE` | empty | Your own setup code, 12 to 256 characters. See [First run](first-run.md). |

## Email

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_SMTP_ADDR` | Required | Mail server, host and port. |
| `HOMEGANIZR_SMTP_MODE` | Required, `starttls` in the example | `starttls` or `tls`. |
| `HOMEGANIZR_SMTP_FROM` | Required | Sender address. |
| `HOMEGANIZR_SMTP_USERNAME`, `HOMEGANIZR_SMTP_PASSWORD` | empty | Login. Set both or neither. |
| `HOMEGANIZR_SMTP_TIMEOUT` | `10s` | Longest wait to send one email, at most `1m`. |

## Links and invite emails

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_INVITES_LIFETIME` | `168h` | How long an invite link works. |
| `HOMEGANIZR_INVITES_HOUSEHOLD_MAIL_LIMIT` | `20` | Invite emails per hour. |
| `HOMEGANIZR_INVITES_HOUSEHOLD_DAILY_MAIL_LIMIT` | `30` | Invite emails per day. |
| `HOMEGANIZR_PASSWORD_RESETS_LIFETIME` | `1h` | How long a password link works, `5m` to `24h`. |
| `HOMEGANIZR_PASSWORD_RESETS_RECIPIENT_LIMIT` | `5` | Password emails to one address per hour. |
| `HOMEGANIZR_PASSWORD_RESETS_REQUEST_LIMIT` | `5` | Password link requests from one network address per hour. |
| `HOMEGANIZR_PASSWORD_RESETS_REQUEST_NETWORK_LIMIT` | `50` | The same for one IPv6 network block (`/48`). |

## Sign-in limits

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_SIGN_IN_EMAIL_LIMIT` | `50` | Wrong tries for one email, from all addresses, that pause it. |
| `HOMEGANIZR_SIGN_IN_EMAIL_WINDOW` | `1h` | Time in which these tries are counted, at most `1h`. |
| `HOMEGANIZR_SIGN_IN_NETWORK_LIMIT` | `200` | Wrong tries per hour from one IPv6 block. |
| `HOMEGANIZR_PASSWORDS_MAX_CONCURRENT` | `4` | Password checks at the same time. Each uses 19 MB for a moment. |
| `HOMEGANIZR_PASSWORDS_MAX_WAITING` | `64` | Requests that can wait for a check. |
| `HOMEGANIZR_PASSWORDS_MAX_PER_ADDRESS` | `3` | Requests of one network address that can run or wait. |
| `HOMEGANIZR_VALKEY_URL` | the Valkey of the stack | Where the limits are counted. Empty: in the memory of the app, and a restart forgets them. |

The app's own default for `HOMEGANIZR_VALKEY_URL` is empty. Never point two servers at the same Valkey database.

## Agents and live updates

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_AGENT_TOKENS_FAILURE_LIMIT` | `20` | Wrong tokens per hour from one network address. Wrong codes and tokens of connected assistants count too. |
| `HOMEGANIZR_AGENT_TOKENS_FAILURE_NETWORK_LIMIT` | `200` | The same for one IPv6 block. |
| `HOMEGANIZR_AGENT_TOKENS_CREATION_LIMIT` | `50` | Tokens one member can make in 30 days. Also how many assistants one member can connect in 30 days. |
| `HOMEGANIZR_AGENT_TOKENS_WRITE_RATE_PER_MINUTE` | `10` | Changes to agent access per member per minute. |
| `HOMEGANIZR_AGENT_TOKENS_WRITE_BURST` | `5` | Changes at once. |
| `HOMEGANIZR_LIVE_PING_INTERVAL` | `30s` | How often the server checks an open window, at least `1s`. |
| `HOMEGANIZR_LIVE_SESSION_CHECK_INTERVAL` | `1m` | How often it checks that the window is still signed in, at least `1s`. |
| `HOMEGANIZR_LIVE_MAX_CONNECTIONS_PER_MEMBER` | `10` | Open windows per member. |

## Places, pictures, clean-up and log

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_PLACES_WRITE_RATE_PER_MINUTE` | `60` | Changes to places and items per member per minute. |
| `HOMEGANIZR_PLACES_WRITE_BURST` | `20` | Changes at once. |
| `HOMEGANIZR_PICTURES_STORAGE` | `disk` | `disk` or `s3` (an object store with the S3 protocol). |
| `HOMEGANIZR_PICTURES_MAX_PER_HOUSEHOLD` | `5000` | Most pictures. |
| `HOMEGANIZR_PICTURES_UPLOAD_RATE_PER_MINUTE` | `10` | Pictures per member per minute. |
| `HOMEGANIZR_PICTURES_UPLOAD_BURST` | `10` | Pictures at once. |
| `HOMEGANIZR_HTTP_UPLOAD_TIMEOUT` | `3m` | Longest upload of a picture. |
| `HOMEGANIZR_PICTURES_S3_ENDPOINT` | empty | Address of the object store, for `s3`. |
| `HOMEGANIZR_PICTURES_S3_REGION` | `us-east-1` | Region, for `s3`. |
| `HOMEGANIZR_PICTURES_S3_BUCKET` | empty | Name of the bucket (storage space). It must exist and be private. |
| `HOMEGANIZR_PICTURES_S3_ACCESS_KEY_ID`, `HOMEGANIZR_PICTURES_S3_SECRET_ACCESS_KEY` | empty | Keys of the object store. |
| `HOMEGANIZR_PICTURES_S3_PATH_STYLE` | `true` | `false` puts the bucket name in the host name. |
| `HOMEGANIZR_SWEEP_INTERVAL` | `1h` | How often old sessions, links and devices are removed, at least `1m`. |
| `HOMEGANIZR_LOG_LEVEL` | `info` | `debug`, `info`, `warn` or `error`. |

If you change the picture storage, the existing pictures do not move. The key of an object store must be able to list, read, write and delete objects in the bucket. If the bucket keeps old versions, it must also list and delete versions.

## Advanced settings

The app also reads these settings, but `compose.yaml` does not pass them from `.env`. To change one, add it under `environment` of the `homeganizr` service in a `compose.override.yaml`. Most people never need to.

| Setting | Default |
|---|---|
| `HOMEGANIZR_ADDR` (address the app listens on) | `:8080` |
| `HOMEGANIZR_METRICS_ADDR` (numbers for monitoring, never make it public) | `127.0.0.1:9090` |
| `HOMEGANIZR_CONFIG` (path of a settings file) | empty |
| `HOMEGANIZR_HTTP_READ_HEADER_TIMEOUT` | `5s` |
| `HOMEGANIZR_HTTP_READ_TIMEOUT`, `HOMEGANIZR_HTTP_WRITE_TIMEOUT` | `30s` |
| `HOMEGANIZR_HTTP_IDLE_TIMEOUT` | `2m` |
| `HOMEGANIZR_HTTP_REQUEST_TIMEOUT` | `15s` |
| `HOMEGANIZR_HTTP_SHUTDOWN_TIMEOUT` | `10s` |
| `HOMEGANIZR_HTTP_MAX_HEADER_BYTES` | `65536` |
| `HOMEGANIZR_HTTP_MAX_BODY_BYTES` | `1048576` |
| `HOMEGANIZR_DATABASE_MAX_CONNS` | `10` |
| `HOMEGANIZR_DATABASE_MAX_CONN_LIFETIME` | `30m` |
| `HOMEGANIZR_DATABASE_STATEMENT_TIMEOUT` | `10s` |
| `HOMEGANIZR_DATABASE_IDLE_IN_TRANSACTION_TIMEOUT` | `30s` |
| `HOMEGANIZR_DATABASE_SLOW_QUERY_THRESHOLD` | `200ms` |
| `HOMEGANIZR_PREVIEW_RATE_PER_MINUTE`, `HOMEGANIZR_PREVIEW_BURST` | `120`, `20` |
| `HOMEGANIZR_TASKS_WRITE_RATE_PER_MINUTE`, `HOMEGANIZR_TASKS_WRITE_BURST` | `60`, `20` |
| `HOMEGANIZR_TASKS_UNDO_WINDOW` | `10s` |
| `HOMEGANIZR_TASKS_ROLL_FORWARD_INTERVAL` | `1m` |
| `HOMEGANIZR_REPOSITORY_CACHE_ENABLED`, `HOMEGANIZR_REPOSITORY_METRICS_ENABLED` | `true` |

The stack sets the database addresses (`HOMEGANIZR_DATABASE_URL`, `HOMEGANIZR_MIGRATE_DATABASE_URL`), `HOMEGANIZR_MIGRATE_APP_ROLE` and `HOMEGANIZR_PICTURES_DIR` itself.
