---
title: Observability
tags:
  - architecture
---

# Observability

Status: The backend emits structured logs and metrics. Docker provides the local observability stack.

Part of [[architecture]]. See [[development#Local tooling]] for the development stack and [[deployment#Other requirements]] for production constraints.

## Observability

The owner must be able to track the app's performance.

| Signal | Produced by | Stored in | Viewed in |
|---|---|---|---|
| Logs | The backend, as structured JSON on standard output, one line per request with `method`, `route`, `status`, `duration_ms`, `bytes` and `request_id` (and the household id once tenancy exists) | Loki, collected from the containers by Grafana Alloy | Grafana |
| Metrics | The backend's `/metrics` endpoint: request rate, duration and errors per route, database query duration, open WebSocket connections, events delivered | Prometheus | Grafana |

- Grafana, Loki, Alloy and Prometheus run in the compose file, with the data sources and a starter dashboard provisioned from files in `ops/`.
- `/metrics` is for the operator only. It is served on its own listen address (`metrics.addr`, default `127.0.0.1:9090`), separate from the public API, so it is never reachable from the internet. In the compose network the backend container exposes it to Prometheus only. Prometheus itself is published on host port 9091. On Linux, Prometheus in Docker cannot reach a host backend bound to `127.0.0.1`; set `HOMEGANIZR_METRICS_ADDR` to an address the Docker bridge can reach.
- Metric labels take values from fixed sets only (HTTP method from a known list, route as the matched pattern, `unmatched` when no route matches, including a known path with the wrong method), never from raw request input.
- `homeganizr_http_panics_total` counts panics in MCP tools as well as in HTTP handlers.
- The Alloy collector, limited to this project's containers, reads logs through the Docker socket, which is equivalent to full control of the host. This setup is for development only. How logs are collected in the cloud is decided when the hosting is chosen.
- Logs and metrics never contain task titles, notes, member names or other household content. Households are identified by id only.
- Metrics are for the operator and describe the app as a whole. There are no per-household metrics and no household-facing export of them (dropped by the owner on 2026-12-05). Metrics are never labelled by household; the household id appears in log lines only, for debugging.
- Prometheus is an addition by the orchestrator: Loki holds logs, and performance tracking also needs a metrics store.

## Logging

Built to this standard across everything that exists (start-up and shutdown, configuration, the request pipeline, handler and repository layers, migrations, the connection pool, MCP). Sign-in, household creation, sign-out, pauses for too many wrong tries and the clean-up timer are logged to the table below. Every later slice arrives logged. The examples in the table describe the standard: those for features not built yet (tokens) are not logged yet. The roll-forward job logs as [[scheduling#Rolling occurrences forward]] says.

Everything that happens is logged, with `log/slog`, as JSON, through the logger carried in the context (which already holds the request id and, once tenancy exists, the household id).

| Level | Used for | Examples |
|---|---|---|
| Debug | Detail needed to follow one request or one decision. Off in production by default. | Each repository call with its duration; a cache hit or miss; the scheduling engine's decision for a task; an MCP tool's dispatch; a WebSocket event and its audience size; a health-check request that succeeded. |
| Info | Things that happened and are normal. | Start-up with the effective configuration (secrets masked); each HTTP request and MCP call; a state change (task created, occurrence completed, member invited, token revoked); a migration applied; the roll-forward job's summary. |
| Warn | Something wrong that the app handled, or that a person should look at eventually. | A refused sign-in; a request rejected by validation or by a disabled MCP tool; a retry; a slow query over a threshold; a request that passed its deadline; a WebSocket client dropped for being too slow. |
| Error | A failure: the operation did not do what was asked. | A database error; a panic; an event that could not be built or published; a job that failed. |

Rules:

- Every layer logs: handlers and MCP at the edge, services for decisions and state changes, repositories at debug, jobs and the hub for their own work.
- An error is logged once, where it is handled, with the wrapped chain; layers below return it without logging.
- The level is configuration (`log.level`, default `info`). `mise run dev` runs the backend at `debug` unless `HOMEGANIZR_LOG_LEVEL` says otherwise.
- Logs carry ids, never content: no task titles, notes, names, emails, tokens, passwords or request bodies. This holds at every level, Debug included.
- The frontend reports unexpected errors to the browser console in development; shipping them to the server is not planned yet.

How it is done:

- Code takes its logger from the context with `observability.FromContext(ctx)` and uses the context-aware `slog` calls. The request id is added to every line when it is written. If a context carries no logger, a fallback logger is used: it writes at Info whatever `log.level` says and marks each line `fallback_logger: true`, so a lost logger is visible and not silent.
- Keys that recur are constants in `backend/internal/observability/` (`request_id`, `route`, `method`, `status`, `duration_ms`, `repository`, `operation`, `tool`, `outcome`, `error`, ...). Elapsed time is always `duration_ms`, a number of milliseconds with fractions. A configured limit or delay uses a key that names its unit (`timeout_ms`, `threshold_ms`, `retry_in_ms`); the configuration logged at start-up shows durations as text (`200ms`). Messages are short constant strings.
- **Requests.** Each HTTP request logs one `request` line when it completes: Info, or Debug for a health check that succeeded so probes do not fill the log. A request with no matching route is logged with the route `unmatched`, never its raw path.
- **Refusals.** A request the app refuses (validation, unknown route, wrong method, body too large, wrong content type, strict JSON, a path routed to another operation, a JSON-RPC batch, disabled MCP tool, invalid tool arguments, an MCP method that is not accepted, a value a domain rule refuses such as an invalid schedule) logs one Warn: `request refused`, `mcp tool refused` for a tool call, or `mcp request refused` for an MCP method. It carries the `rule` that was broken, the `field` when there is one, and a fixed `reason` when there is one. Never the rejected value, the body or the schema. The `reason` is a stable identifier or the English text, never the translated message sent to the client.
- **Repositories.** The generated query-log layer (see [[architecture#Repository layers and their generator]]) logs each call at Debug and a `slow query` Warn over `database.slow-query-threshold` (default `200ms`). There is no database driver tracer: SQL text and arguments are never logged.
- **Start-up and shutdown.** Start-up logs the effective configuration, the database pool's limits, the repository chain as wired, each listener with its address, then that it is ready. Shutdown logs the signal, the start of the drain, each component stopped, and completion. A command that fails logs one Error with the cause and exits with a non-zero status. A start-up interrupted while it waits for the database is not a failure: it logs an Info line and exits cleanly.
- **Secrets are masked by type.** Database and Valkey addresses have the type `config.DSN`, which never shows its raw value, however it is printed: it prints without user or password (an address whose user or password part is ambiguous is hidden whole), with query values only for a few harmless keys such as `sslmode`, and is hidden whole when it cannot be parsed with confidence or carries a query key it does not know. A unix-socket address prints with its socket path hidden. An address that is ambiguous (a `#`, an `@` in the database path, a query parameter without `=`) is refused at start-up, naming the setting and never the value; every `DSN` field is checked, map keys included. The configuration logs itself field by field, and a test fails when a field is added that is neither a masking type nor on the list of fields known to be harmless. A kind of field the code cannot classify is masked, and so is any text inside a list or a map, keys included.
- **Errors carry no content either.** "Never content" wins over "the wrapped chain". The `error` attribute is built from an allowlist: text written by this project's own code (a generator, `backend/tools/errgen`, lists the constant text of every error the project creates), a few safe standard errors such as a cancelled context, and a fixed description for each known kind. A PostgreSQL error is its error code, constraint, table and column; a connection error is a fixed text with host, port and database, never the user or the password. A system error number, a network operation and a system call are described by name, without any address. The message of any other library error is replaced by `detail hidden` and its Go type, because such messages can quote the value they refused. In the project's own error texts, whatever was formatted in with a verb other than `%w` shows as `[value hidden]`, numbers included; a library error that happens to have the shape of one of our texts is treated the same way. Error types defined in the project are trusted to print themselves, so they must carry only field and parameter names. A consequence for developers: put ids in log attributes, not in error text.
- **Migrations** log each migration applied or rolled back, a summary after `up` and `status`, a Warn when they wait for the advisory lock or give up on a lock, and an Error naming the migration that failed. `migrate status` still prints its table.
- **The scheduling engine** stays free of logging, being pure; the services that call it log its decisions.
- **Not logged on purpose:** scrapes of `/metrics`; the generated cache pass-throughs (cache hits and misses are logged when real caching exists).
- **Tests assert the log lines that matter**, through the capturing helper in `backend/internal/logtest/`, including that a rejected value or a secret is absent from the log.
- **In the web app**, every unexpected error goes through one function, `reportError` in `web/src/lib/report-error.ts`: render errors (a top-level error boundary), uncaught exceptions, unhandled promise rejections, and failed queries and mutations. In development it writes to the console; in production it does nothing yet, and it is the single place errors would be shipped from. The error boundary shows no fallback screen yet: that needs a design and translated text, and is tracked as its own issue, "Show a fallback screen when the app crashes". Once the API has its own error type, `reportError` logs that error's name, status and code and not the whole value. A failed query or mutation is reported only when it is unexpected: an answer the server made on purpose for the person (a 4xx, carried as `ServerMessage` with its status and translated message) is shown, not reported.
