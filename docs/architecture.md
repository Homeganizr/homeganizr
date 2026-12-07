# Homeganizr — architecture

Status: requirements and stack set on 2026-12-05. This document describes the target. What exists today is the skeleton: tooling, the Docker services, configuration, logging to the standard below, HTTP metrics, and one health-check endpoint running through handler, service, cache, query metrics, query log and storage.

Also built, reviewed, with the review's fixes applied: the MCP server with its generator (`mcpgen`), request validation against the contract, the React app shell with the arcade components, and the fixes from the first reviews (server limits and timeouts, separate metrics listener, pool settings, migration locking). Translations are built (see "Translations"), with the schedule preview endpoint as the first caller of the scheduling engine.

Also built: the repository generator (`repogen`) with the query-metrics and query-log layers, and the scheduling engine (`backend/internal/schedule/`), called so far only by the schedule preview endpoint.

Also built: tenancy with the two database roles and row-level security, the transactors, sessions and the authenticator, with the first product feature, "Create a household and sign in".

Also built: live updates over WebSocket (see "Real-time events"): the endpoint, the hub and the publisher, with the messages listed in its table, and in the browser the live connection, generated Zod schemas and the organisation of queries described in "Frontend data".

Also built: rooms (see [[product#Rooms]] and "Rooms" under "Households and tenancy"), the first household data beyond members, with the first live message addressed to a whole household.

Also built: [[#Household email confirmation]], including the signup screens, confirmation storage and mail delivery.

Also built: one-off tasks ([[product#One-off tasks on Now]] and [[#Tasks and occurrences]]): the `tasks` and `occurrences` tables, the Now screen and the task editor as far as a one-off task needs, with their live message.

Also built: tasks that repeat after completion ([[product#Tasks that repeat after completion]] and [[#Tasks and occurrences]]), the first repeating kind: completing or discarding sets the next occurrence, and an undo takes it back.

Also built: [[#Members and invites]] ([[product#Members and invites]]): the `invites` table, invite mail, the join screen and the Members panel on House, with their live messages.

Also built: tasks that repeat on the calendar, the miss policy and the job that rolls occurrences forward ([[product#Tasks that repeat on the calendar, and auto-discard]], [[#Tasks and occurrences]] and [[#Rolling occurrences forward]]).

Also built: the Upcoming screen ([[product#Upcoming]]), with `getUpcoming` in [[#Tasks and occurrences]]: the first reader of the scheduling engine's projections outside the editor's preview.

Not built yet: forgotten-password links, access tokens, pausing and deleting tasks, and every other product feature.

## Requirements

| # | Requirement | Source |
|---|---|---|
| R1 | The project is open source. Nothing secret may ever be committed. | Owner |
| R2 | The same codebase serves self-hosting and a future cloud version with many households. | Owner |
| R3 | The backend must be fast under load. | Owner |
| R4 | The API is contract-first: the OpenAPI document is updated first, code is generated from it, and generated code is never edited by hand. | Owner |
| R5 | Every change that another screen needs to know about is pushed over WebSocket, to one member or to the whole household. | Owner |
| R6 | Mainstream, proven languages and frameworks only. | Owner |
| R7 | Clear layering with standard patterns: repositories, and a cache layer around database reads that may start as a pass-through. | Owner |
| R8 | Colours are driven by CSS variables so that colour variants can be offered later by swapping variable values. | Owner |
| R9 | Development does not pollute the local system: tools come from mise, services from Docker. | Owner |
| R10 | The Docker setup includes the database, Redis or an open-source fork, Grafana and Loki. | Owner |
| R11 | The owner can track the app's performance, including database query performance through a dedicated repository layer. | Owner |
| R12 | Members can connect an AI agent to their household through MCP. | Owner |
| R13 | A command generates and keeps in step the storage stubs, the cache pass-throughs, the metrics wrappers and the query-log wrappers from the repository interfaces. Cache and metrics are switchable by configuration. | Owner |
## Layers

Dependencies point downward only.

| Layer | Responsibility |
|---|---|
| Transport (generated) | HTTP routing, request and response types. Generated from the OpenAPI document. Never edited. |
| Request pipeline (`backend/internal/api/`) | Hand-written, one instance for HTTP and MCP: body limit, validation against the contract of the operation the router matched, parameter decoding, per-operation middlewares, then the handler; and the standard error answers. A JSON body is read once, by a strict decoder (`strictjson.go`), and the handler receives exactly the value that was validated. |
| Handlers | Implement the generated server interface. Translate between transport types and domain types. No business rules. |
| Services | Business rules. They call the scheduling engine, a separate package of pure functions with no I/O and no clock (`internal/schedule`): dates are whole days in its own `Date` type, and "today" is always a parameter, so it can be tested exhaustively. |
| Repositories (interfaces) | What the services need from storage, expressed per aggregate (tasks, occurrences, members, rooms, households). |
| Cache | Wraps each repository behind the same interface. A pass-through at first. Optional, by configuration. |
| Query metrics | Wraps each repository behind the same interface and records the duration and outcome of every call. Optional, by configuration. |
| Query log | Wraps each repository behind the same interface and logs every call at Debug, and a slow call at Warn. Always present; the log level decides what is written. |
| Storage | The database implementation of the repositories. |
| Events | A publisher interface the services call after a change. Delivers to WebSocket connections. |

The same layers as a picture. An HTTP request and an MCP tool call enter by different doors and share everything from the request pipeline down.

```mermaid
flowchart TD
    Browser[Browser] --> HTTP[Transport, generated from the contract]
    Agent[AI agent] --> MCP[MCP tools, generated from the contract]
    HTTP --> Pipeline[Request pipeline]
    MCP --> Pipeline
    Pipeline --> Handlers[Handlers]
    Handlers --> Services[Services]
    Services --> Engine[Scheduling engine, pure functions]
    Services --> Repos[Repository interfaces]
    Services --> Events[Events publisher]
    Repos --> Cache[Cache, optional]
    Cache --> Metrics[Query metrics, optional]
    Metrics --> Log[Query log]
    Log --> Storage[Storage, PostgreSQL]
    Events --> WS[WebSocket connections]
```

## Repository layers and their generator

Each repository interface in `backend/internal/store/` is the single source of truth. A generator in the repository (`backend/tools/repogen`, run by `mise run generate`) reads every interface and keeps four structs in step with it. (A third, small generator, `backend/tools/errgen`, also run by `mise run generate` and covered by `check-generated`, lists the project's own error texts for the logging allowlist; see "Logging".)

| Struct | What the generator writes for each interface method | Hand-written code |
|---|---|---|
| Storage (PostgreSQL) | If the method is missing: a stub that returns a "not implemented" error. | The real query. Once written, the generator leaves the method alone. |
| Query metrics | Always: a method that times the call, records duration and outcome under the repository and method name, and calls the next layer. | None. Fully generated. |
| Query log | Always: a method that times the call, logs repository, operation, duration and outcome at Debug, logs a Warn when the call is slower than `database.slow-query-threshold`, and calls the next layer. Never arguments, results or error text. | None. Fully generated. |
| Cache | If the method is missing: a pass-through to the next layer. | Real caching for a method, when wanted. Once written, the generator leaves the method alone. |

How it finds and names things:

- It processes every exported interface in `internal/store/` whose name ends in `Repository`. `HealthRepository` produces `health_gen.go` in `internal/store/postgres/`, `internal/store/querylog/`, `internal/store/querymetrics/` and `internal/store/cache/`.
- Every interface method must take `context.Context` first and return `error` last; the generator refuses anything else.
- The storage and cache struct declarations and constructors are hand-written. The cache struct must have a field `next` of the interface type.
- The metric is `homeganizr_repository_call_duration_seconds`, labelled `repository`, `method` and `outcome` (`ok` or `error`).
- Both switches, `repository.cache.enabled` and `repository.metrics.enabled`, default to on.

Rules:

- Generated code goes in `*_gen.go` files that are never edited. Hand-written methods live in a sibling file on the same struct; the generator detects them and does not generate that method.
- Removing or renaming an interface method removes its generated code on the next run. A hand-written method that no longer matches the interface makes the generator fail with a message naming it.
- Each struct carries a compile-time assertion that it satisfies the interface.
- A method promoted from an embedded type counts as hand-written. Storage structs therefore hold sqlc's `Queries` in a named field and never embed it; embedding it makes the generator fail.
- `mise run check-generated` fails if a storage stub remains, so "not implemented" cannot reach a release. The stub returns an error and does not panic, so a forgotten method fails one request, loudly, and not the process.

Wiring, at startup, from configuration:

- The chain is storage, then query log, then query metrics, then cache, then the services. The query log and the metrics sit under the cache so they measure real database time, not cache hits.
- The query log has no switch: it is always in the chain, and costs nothing measurable when Debug is off and the call is not slow.
- A layer that is switched off is simply not placed in the chain. No no-op type is needed: the services hold the interface and cannot tell the difference.
- Cache hit and miss counts belong to the cache layer when real caching is added.

## Go conventions

- **Context everywhere.** One root context is created in `main`, cancelled on interrupt or termination, and passed down to every component. Every function that does I/O or can block takes `ctx` as its first parameter, from the handler through service, cache, metrics and repository to the database call. Goroutines are started with a context and stop when it is cancelled.
- `context.Background()` and `context.TODO()` appear only in `main` and in tests. A context is never stored in a struct.
- The request id, the tenant context and logger attributes travel in the context.
- The linter enforces these rules (contextcheck, noctx, containedctx, fatcontext), and the logging rules: sloglint requires the context-aware `slog` calls, constant messages and constant snake_case keys, global `slog` calls are banned, and so are printing (`fmt.Print*`, `print`, `println`, writing to standard output or error directly), the standard `log` package and building a logger anywhere but in the logging package and its test helper, in `backend/internal/` and `backend/cmd/`. Command writers and raw file handles are banned the same way. The marked exceptions are the bridge that sends net/http's own error log through `slog`, the table printed by `migrate status` and the output of `version`; every `//nolint` must name its linter and give a reason. Generators under `backend/tools/` are command-line tools and may print.
- Configuration is read once, by Viper, from flags, then environment variables prefixed `HOMEGANIZR_`, then an optional file, into one typed struct validated at startup. Nothing else reads the environment.

## Agent access (MCP)

Members can connect their own AI agent to their household through the Model Context Protocol. MCP carries the same weight as the HTTP API: adding an API operation means adding its MCP tool, in the same step.

- **Generated from the contract.** A generator (`backend/tools/mcpgen`, run by `mise run generate`) reads `api/openapi.yaml` and produces one MCP tool per operation: its name from the `operationId`, its description from the summary and description, its input schema from the parameters and request body, without read-only properties. A generated tool is data, not logic: at run time each call is turned into the operation's HTTP request and sent through the request pipeline, which is the only way the MCP code can reach an operation.
- An operation is exposed unless it is marked `x-mcp: false` in the document (sign-in, token management and MCP settings themselves are marked so). `check-generated` fails if the tools are out of step with the document.
- **Per-household control.** Each household can switch MCP off entirely or switch individual tools on and off in its settings. A disabled tool is not listed to the agent and is refused if called.
- The backend serves MCP over streamable HTTP at `/mcp`, in the same process as the API, using the official Go SDK (`github.com/modelcontextprotocol/go-sdk`).
- MCP tools contain no business rules of their own. A tool call goes through the same contract validation and the same strict middlewares as the HTTP operation, in one shared pipeline, so MCP accepts exactly what HTTP accepts and a check added for one cannot be missing from the other.
- Authentication and household resolution are done once per transport (HTTP middleware; the MCP connection) and placed in the context. Authorisation, such as owner-only settings, lives in the services, which both transports call.
- Each tool call gets its own request id; the id of the HTTP request that carried it is logged beside it as `parent_request_id`. A call logs one Info line when it completes, with the tool, the outcome and the duration, and never its arguments or its result. The server is stateless, so a session's opening (`initialize` or `server/discover`) is logged as `mcp session opened` and there is no closing to log. An MCP method that fails inside the server logs an Error, `mcp method failed`. A transport failure is logged at Error once, by the SDK through our logger; our own line for it is at Debug.
- A panic in any MCP method (a tool call, the tool list, the household policy) is recovered, logged and counted like an HTTP panic, and answered with the standard error. Invalid arguments are reported as invalid, the equivalent of HTTP 400.
- A tool result that is a JSON object is returned as structured content; a list is returned as text only.
- One deliberate difference: an unknown argument name is refused over MCP, so the published input schema stays truthful, while HTTP ignores an unknown query parameter.
- If the household's tool policy cannot be read, the tool counts as disabled.
- Each tool is bound to its operation: a call whose path arguments would route to a different operation is refused, path values are escaped so they stay one segment, and `mcpgen` fails when a templated path could be shadowed by a sibling route.
- `/mcp` accepts one message per request. Batches receive the dedicated HTTP 400 refusal before SDK negotiation. Empty bodies, body limits, and HTTP or MCP negotiation failures use the applicable transport response.
- For a single message that reaches JSON-RPC validation, invalid JSON or UTF-8 returns HTTP 400 with code `-32700` and a null id. An invalid JSON-RPC envelope returns HTTP 400 with code `-32600` and the request id when it can be read, or a null id otherwise. An unknown method call returns code `-32601` with the request id, using HTTP 400 for legacy MCP versions and HTTP 404 from `2026-07-28`. The protocol errors use fixed English text.
- The generator is tested against real generated code: a test contract in `backend/internal/mcp/fixture/`, regenerated by `mise run generate` and covered by `check-generated`, whose tests compare every refusal over MCP with the same request over HTTP.
- A connection acts as one member of one household. The tenant context and the database rule apply exactly as for HTTP requests.
- First version: a member creates a personal access token in the app and gives it to their agent. Tokens are stored hashed, can be revoked, and are shown once. OAuth sign-in for hosted agent clients comes with the cloud version.
- Changes made through MCP publish the same WebSocket events as any other change.
- MCP exposes what the app shows and nothing more: missed, discarded, expired and superseded occurrences are not returned.
- Order of work: the generator is built before the first product endpoints, so every endpoint ships with its tool.

## Development workflow

1. Change `api/openapi.yaml` first.
2. Regenerate server code, MCP tools and client code.
3. Wire the generated code in handlers and in the frontend. Generated files are never edited.
4. CI regenerates and fails if the result differs from what is committed.

WebSocket event payloads are defined as schemas in the same OpenAPI document, so their types are generated on both sides as well.

## Households and tenancy

One deployment serves many households from one database. A self-hosted install is the same application with one household (or a few).

- Every household-owned row carries a `household_id`.
- A request's household is resolved once into a **tenant context** that travels with the request. Today it comes from the signed-in member: the authenticator (below) finds the session, and the session names the member and the household. A member belongs to exactly one household, so nothing in the address is needed. Resolving by subdomain, custom domain or path prefix remains possible later, as a check added in front; it is not built.
- Repositories take the tenant context and cannot run a household-scoped query without it. Services never write a `household_id` filter by hand.
- The database enforces the same rule a second time with row-level security, so a missed filter returns nothing instead of another household's data. For this to hold:
  - There are two database roles. The **migration role** owns the tables and is used only by `homeganizr migrate`. The **application role** is used by `serve`; it is not a superuser, owns nothing and cannot bypass row-level security. Each has its own connection setting.
  - **The application role is not created by migrations** (owner's decision, 2026-12-05). In development, a database init script in the Docker setup (`ops/postgres/init/`) creates it when the database is first started, and `mise run db:role`, run by `db:up` and safe to repeat, creates it in a database that already existed. CI creates it in its own step. The role's name is a setting of the migrations (`migrate.app-role`, default `homeganizr_app`). Anywhere else, the operator creates it before the first start; [[deployment]] gives the exact statements. Migrations only grant that role its rights on the tables they create, and fail with a clear message if the role does not exist.
  - Every table of household data (`households`, `members`, and every later one: tasks, occurrences, rooms, invites) has row-level security enabled **and forced**, with a policy on the transaction-local setting `app.household_id`. An unset value matches no row.
  - **Identity tables are filtered by what the request presents** (orchestrator's decision, 2026-12-05, changed after the database and security reviews). Some questions must be answered before any household is known: which account has this email, which session has this token. `credentials` (email, password hash, member and household ids) and `sessions` (token hash, member and household ids) have row-level security enabled and forced like household tables, with policies keyed on transaction-local settings: a sign-in can read only the row for the normalised email it was given; a request can read, renew or end only the session whose token hash it presents; a household transaction reaches only its own household's rows and cannot insert a row for another. No code path can list or read emails, hashes or sessions across households. Only the **identity transactor** sets the credential-email and session-token lookup settings, and only for its transaction. Ordinary household transactions and identity transactions refuse each other's queries. The [[#Household email confirmation|confirmation transaction]] also sets a pending-confirmation lookup to let it consume the link atomically with signup. Joining a household has a lookup of the same kind, `app.invite_token_hash`, set only in a transaction with no household, which can read the one invite whose token hash was presented (see [[#Members and invites]]). Expired sessions are removed by one `SECURITY DEFINER` function with a fixed search path, which only the application role may run: it takes no argument, deletes only sessions that have ended by the database's own clock, across households, and returns how many. Stored emails carry a check that they are lower-case. Grants are per column and per command. `sign_in_throttles` and `rate_limits` hold hashed keys only and have no row-level security.
  - `serve` refuses to start when its role could take the policies apart: a superuser; a role that can bypass row-level security or create roles; the owner of the database, of a schema or of any of the app's tables, directly or through a role it inherits; a role that can create objects in the database or in a schema; a member of PostgreSQL's built-in all-data, maintenance or server-file roles; a role holding TRUNCATE, TRIGGER or REFERENCES on a table; a role with REPLICATION (a copy of the database skips every policy) or CREATEDB; a member of the built-in monitoring roles (`pg_monitor`, `pg_read_all_stats`, `pg_read_all_settings`, `pg_stat_scan_tables`), which show other sessions' queries and settings.
  - PostgreSQL 15 or later is required; `migrate` and `serve` refuse an older server. Migrations pin the search path around their dynamic SQL and name every object with its schema; a migration's down revokes what its up granted. The pool's search path is `public, pg_temp`, so a temporary table cannot hide a real one.
  - Household repositories reach the database only through one helper, the **transactor** (owner's decision, 2026-12-05). A service calls `tx.Do(ctx, func(ctx) error { ... })`; the helper opens a transaction, sets `app.household_id` for that transaction from the tenant context, puts the transaction in the context, and commits or rolls back. The transaction is opened at READ COMMITTED explicitly, whatever the server's default, because the advisory locks taken inside it (see "Rooms" below) rely on each statement seeing what was committed before it. Repository methods take their queries from the transaction in the context and return an error if there is none, so no household query can run outside `Do`. Services never import the database driver, and neither services nor handlers may import `internal/store/postgres` (a lint rule refuses it); repository interfaces carry no transaction method, so the cache and metrics layers are unaffected. `repogen` keeps refusing extra exported methods on repository structs. The setting is never made at session level, because connections are pooled.
- The authenticator runs after routing, per operation, in the shared request pipeline, so HTTP and MCP behave the same: an operation the contract marks as needing a member answers 401 `not_signed_in` without one. The contract validator is given a no-op authentication function; it checks the shape of a request, never who sent it.
- **Rooms.** The `rooms` table is household data under the rules above. Three things about it are worth knowing:
  - *Names* are unique per household ignoring case. The service decides what "the same name" means, not the database, so the rule does not depend on the database's locale: it stores the name in Unicode's composed form (NFC), with every kind of space turned into one ordinary space, runs of spaces reduced to one and the ends trimmed, and beside it a key, `name_key`, computed in this order: the composed name, with every character Unicode marks as ignorable by default removed (joiners, variation selectors and the like), then full case folding (`golang.org/x/text`), then composed again, since removing and folding can undo it. Every writer of the table must compute the key this way; the database does not check it. A unique index on (household, `name_key`) holds the rule even if two requests race, and the service turns its refusal into 409 `room_name_taken`. So "Écurie" and "écurie" are one name, as are "straße" and "STRASSE", and an "é" typed as one character or as "e" plus an accent, and "Kitchen" with or without an invisible joiner inside it. A name is 1 to 40 characters, counted on the composed, trimmed name. Refused with 422 `invalid_name`: control characters, line and paragraph separators, and every invisible or blank-rendering character (the table is `backend/internal/service/roomname_chars.go`), with two exceptions that real names need. The zero-width joiner and non-joiner are allowed only between two visible characters, never two in a row (emoji families, Persian; changed with the one-off tasks slice, after its security review, so that a name or a task's text cannot carry a run of them. One joiner between two letters is still accepted wherever it stands, since telling the useful ones apart needs rules per script: a text can therefore carry about one hidden bit per gap, an accepted cost. A joiner before a space or at the end is refused, which costs the old spelling of a few Malayalam word endings); they never count as a visible character and never make a different name. The two emoji and text variation selectors (U+FE0E, U+FE0F) are allowed once, directly after a visible character. A known cost: the Mongolian variation selectors and two Khmer vowel signs are in the refused family, so a room name in those scripts that needs them is refused.
  - *Order* is a stored position per room. Adding, removing and reordering first take an advisory lock for that household, held for the transaction (`pg_advisory_xact_lock`), waiting at most 2 seconds for it (`lock_timeout` is set for that one call and put back right after, so no later statement is under it; past that the answer is 503 `unavailable` and a Warn is logged); the count for the 100-room ceiling and the next position are read under it. Removing a room then also takes the household's tasks lock, before the room's row (see [[#Tasks and occurrences]], Locks); past 2 seconds it answers 503 `unavailable` too. Renaming takes no lock. A deferred unique constraint on (household, position) is the second line of defence. Removing a room leaves a gap in the positions, which is harmless: only the order matters, and the next reorder closes it.
  - *Reordering* (`PUT /api/v1/room-order`) takes the complete list of room ids and is refused with 409 `rooms_changed` unless it is exactly the household's current set, so a browser working from an old list refetches instead of overwriting. The address is not `/rooms/order` because `mcpgen` refuses a fixed path that a templated sibling (`/rooms/{roomId}`) could shadow.
  - Other refusals: 422 `invalid_name`, 409 `too_many_rooms`, 404 `room_not_found` (the same answer for an unknown id and another household's id). Every change publishes `rooms.changed` (see "Real-time events"). Room writes are limited per member (`rooms.write-rate-per-minute`, default 60, `rooms.write-burst`, default 20; 429 with `Retry-After`), kept in each instance's memory like the schedule preview's limit. A request from another site carries no session, since the cookie reader ignores it, so these operations answer it 401 `not_signed_in`.

  ```mermaid
  sequenceDiagram
      participant A as Member A
      participant S as Rooms service
      participant DB as PostgreSQL
      participant H as Hub
      A->>S: reorder, with the full list of ids
      S->>DB: take the household's lock
      S->>DB: compare the list with the current rooms
      alt same set
          S->>DB: write the positions, commit
          S->>H: publish rooms.changed (a bare signal), audience: the household
      else a room was added or removed meanwhile
          S-->>A: 409 rooms_changed
      end
  ```
- **Sessions.** A session is a random 32-byte value; only its SHA-256 is stored. It lasts 30 days after its last use (`last_used_at` is written at most about once an hour). Signing in or confirming a new household issues a new one. Signing out deletes that one. The web cookie is `__Host-homeganizr_session` with HttpOnly, SameSite=Lax, Path=/ and Secure. When `session.cookie-secure` is turned off, which only the development tasks do, it is `homeganizr_session` without Secure. The reader accepts only the name that matches the setting. The cookie reader ignores the cookie on a state-changing request from another site, so a request that needs a session receives 401 `not_signed_in`. Sign-in, signup, confirmation, sign-out and the WebSocket handshake refuse cross-origin requests with 403 `cross_origin`. Expired sessions and stale counters are swept on a timer (`sweep.interval`, default 1h), at start-up and then at each interval, each table in its own transactions. Both counter tables are deleted in batches of 1000 that skip rows a sign-in or a creation holds, so the sweep never waits on them. A Warn is logged at start-up when the cookie is insecure.
- **Passwords** are hashed with argon2id, the parameters stored with the hash; at most `passwords.max-concurrent` (default 4) are hashed at once. Sign-in with an unknown email costs the same time as a wrong password and leaves the same rows. Waiting for a turn to hash is bounded: at most `passwords.max-waiting` (64) requests wait, and one network address may have `passwords.max-per-address` (3) waiting or in flight; beyond either the answer is an immediate 429. Such a try never reached the password check, so it is given back on the email-and-address pair and on the per-email count, and stays counted on the address and the /48: a flood pauses its own networks, not the member. (When many refused tries for one email arrive at the same instant, a pause can still start before they are given back.) The Warn names which cap refused and is written at most once a minute per cap, with a count. A sign-in that still waits too long is answered with the standard timeout and logged at Warn.
- **Limits.** Wrong sign-in tries and household confirmation requests are counted in PostgreSQL, under hashed keys, so they hold across several instances. Wrong tries are counted per email and network address together (an IPv6 address counts as its /64), per address, and per email across all addresses (`sign-in.email-limit`, default 50, per `sign-in.email-window`, default 1h); A whole IPv6 /48 is also counted together (`sign-in.network-limit`, default 200 wrong tries an hour). Requests for a household confirmation email are limited per address (an IPv6 address counts as its /64) and per /48 (`households.creation-network-limit`, default 50 per `households.creation-window`). `sign-in.email-window` is at most 1h, the time a counter lives, and `sweep.interval` at least 1m. [[product|The product specification]] gives the behaviour. Each counter table has a ceiling (`counters.max-rows`, default 1,000,000): at the ceiling, a sign-in or confirmation request that would need a new row is refused with the wait answer before the password is checked, announcing the time left until the next sweep (between 1 second and `sweep.interval`), a Warn is logged at most once per sweep interval, and it clears as the sweep removes old rows. The ceiling can be overshot by a few rows per request in flight and by what other instances add between counts (rows are counted in the database at most every 10 s). The schedule preview's limit per member (`preview.rate-per-minute`, `preview.burst`) is kept in each instance's memory; a preview given a task counts against it like any other, a 404 included. The client's address is the connection's address unless `http.trusted-proxies` lists proxies whose forwarded header may be believed (default: none).
- **Identifying a request is separate from how the proof arrives** (owner's decision, 2026-12-05). The web app carries its session in a cookie. Mobile apps will come later, and agents use access tokens, so the backend must accept other carriers. One step, the authenticator, turns a request into "this member of this household" and places it in the context; each carrier (the session cookie today; a header for apps and tokens later) is a small reader in front of it. Nothing below that step knows or asks how the member was identified. A session is a record of a signed-in device, not a cookie: nothing about it depends on the browser. Protections that exist only because of cookies, such as those against cross-site requests, belong to the cookie reader and are not required of other carriers.
- Custom domains as a paid option are not built now. The resolver design leaves room for them.

Rejected alternative: one container and database per household. It isolates well but multiplies cost and operations per sign-up and makes upgrades and migrations a fleet problem.

### Tasks and occurrences

The member-facing rules are in [[product#One-off tasks on Now]]; the states of an occurrence are in [[product#Occurrence states]]. All three kinds of task exist: one-off, repeating after completion ([[product#Tasks that repeat after completion]]) and repeating on the calendar ([[product#Tasks that repeat on the calendar, and auto-discard]]).

**Storage.** Two tables of household data, under the rules of [[#Households and tenancy]]: row-level security enabled and forced, grants per column and per command.

- `tasks` holds the definition: title, notes, schedule, optional member and room. The schedule is stored in columns named after its kind: `schedule_kind` (`one_off`, `after_completion` or `calendar`) with, for a one-off task, `one_off_mode` and `one_off_date`, and for a task that repeats after completion `after_completion_every` (1 to 999), `after_completion_unit` and `after_completion_first_due`; a check per kind holds that exactly the columns of the kind are set. `schedule_end` is the optional end date of a repeating task, named for the schedule and not for the kind so that the calendar kind can use it; a check refuses one before the first due date. The calendar kind has its own nullable `calendar_*` columns under the same per-kind check; its chosen weekdays are one bitmask column, read back Monday first. `miss_policy` is a NOT NULL column whose default is stays until handled, so tasks from before it keep staying. `time_of_day` is a nullable `time` column holding the task's optional [[product#Time of day|time of day]] in the household's time zone; a check holds it to a whole minute and another refuses one on a one-off task with no date. Its migration's down drops the column without a refusal: a time is an indication, and nothing else is lost with it. Nothing is stored as JSON. The migration that added the calendar kind refuses to run down while a calendar task or an auto-discard task exists. The migration that added the after-completion kind refuses to run down while a repeating task exists, since going down would lose it; the `follows_id` links are dropped by the down without a refusal, since they serve only an undo, for seconds.
- `occurrences` keeps every instance that was ever anybody's to do, with its state (open, done, discarded, expired, superseded), its date when it has one, and for a state change the day it took effect in the household's time zone, the member who acted and when. All five are written: expired by [[#Rolling occurrences forward]], recorded on the occurrence's own date and naming no member. The date is a whole day. An occurrence stores no time: the [[product#Time of day|time of day]] belongs to the task (below), so every occurrence of a task has the same one.
- **The next occurrence names the one it follows.** When completing or discarding an occurrence of a repeating task opens the next one, the new row's `follows_id` names the occurrence that was acted on (the reference carries the household and the task, so an occurrence only ever follows one of its own task; a row cannot follow itself, a unique partial index allows one follower per occurrence, and the reference refuses the removal of a row that another one follows, so deleting can never cut a link). This is how an undo finds what the action created. It is the one case where a row is deleted: an undo removes the follower, which nobody ever had to do ([[product#Tasks that repeat after completion]]). The application role's DELETE on `occurrences` is narrowed by a restrictive row-level policy to rows that are open and have `follows_id` set, on top of the household policy. That is all the database holds: that the row deleted is the one the action being undone created, within the undo window, is the service's rule. The database does not protect an occurrence's history against the application role, which can already change a state.
- Every reference names the household together with the row, so the database refuses to pair a task with another household's member or room, or an occurrence with another household's task. Removing a member or a room empties that one column on its tasks (`ON DELETE SET NULL` with a column list, which is why PostgreSQL 15 is the minimum).
- Every date column refuses `infinity` and `-infinity`, `households.roll_forward_at` included, and an expired occurrence names no member and always has a date.
- A partial unique index on (household, task) for open occurrences holds "at most one open occurrence per task", and is also what Now and the ceiling count read. The household is in the key so that another household naming an existing task gets the ordinary "not found", not a constraint error that would say the task exists.

**Operations.** All need a member, and all are MCP tools.

| Operation | Address | Notes |
|---|---|---|
| `getNow` | `GET /api/v1/now` | The household's day and three lists, already sorted: `due_today`, `still_open`, `any_time`. Open occurrences only; the answer has no state field. It first brings the household up to date when something is due ([[#Rolling occurrences forward]]), so it can write, and can answer 503 `unavailable`, with a message of its own, when another walk of the same household does not finish within a few seconds: up to 2 for the instance's walk lock and 2 more for the roll-forward lock, about 4 in all, and about 8 in the rare case where the day turns during the first walk and a second one is needed; the request timeout caps it. It is not counted by the write limit; the single walk per household is what bounds its cost. |
| `getUpcoming` | `GET /api/v1/upcoming` | What [[product#Upcoming]] shows: `today`, the window (`from` is tomorrow, `to` is today plus 35 days), `tasks` and `days`. `days` holds only the dates that have something, ascending, each with its `entries` already in [[product#The order of a day\|the order of a day]] (the same comparison as Now). Each task is sent once, in `tasks` (what a Now row carries: title, schedule, time of day, person, room), and an entry names its task by `task_id`: a daily task appears on 35 dates, and repeating it on each made the answer of a household at its limit of 1000 tasks tens of megabytes, where it is now about 3.5 (a test holds it under 4). The arrays carry their bounds in the contract: 1000 tasks, 35 days, 1000 entries a day. An entry is either the task's open occurrence (`actionable: true`, with its `occurrence_id`, which the existing complete, discard and undo operations take) or a projection (`actionable: false`, no identity): the later dates of a calendar task, computed on each read by the scheduling engine's `Project` up to the task's end date and never stored. `deadline: true` marks a one-off shown on its deadline day. It brings the household up to date first, through the same code as `getNow`, with the same 503. No state field, nothing closed. |
| `createTask` | `POST /api/v1/tasks` | Creates the task and its open occurrence in one transaction. Answers a `SavedTask`: the task plus, when it is not on Now today but will be, `shows_on_now_from`, the first day it will be there, worked out in the save's transaction from the engine's `NowSection`; the editor uses it to say "Saved. It will show on Now on". `updateTask` answers the same. The schedule is a `TaskSchedule`: one-off, after-completion or calendar. `miss_policy` (`autoDiscard` or `staysUntilHandled`, camelCase like the other schedule values of the contract; the database keeps its own spelling) is optional; left out, it is the default of the schedule's kind. A one-off task with no date is always stored as `staysUntilHandled`, whatever is sent, and a database check holds it ([[product#If the day passes]]). `time_of_day` is optional: `HH:MM` on a 24-hour clock, in the household's time zone, whatever the member's [[product#Time format|time format]]. It is refused with 422 `invalid_time_of_day` when it is not a time, and when the task is a one-off with no date. `getTask` and each entry of `getNow` carry it when the task has one. |
| `getTask` | `GET /api/v1/tasks/{taskId}` | The definition, for the editor, with its `miss_policy`. Nothing about occurrences. |
| `updateTask` | `PUT /api/v1/tasks/{taskId}` | Every field is sent; one left out is emptied, `time_of_day` included (that is how a time is removed), except `miss_policy`, which keeps its stored value when left out (it is the one field that does: it has no empty value, and an older client must never reset it), even when the kind changes. An edit that leaves a one-off task without a date stores `staysUntilHandled`. A `PUT` and not a `PATCH` because the generated Go types cannot tell a missing field from a `null` one, and "nobody" and "no room" must be sayable. |
| `completeOccurrence`, `discardOccurrence` | `POST /api/v1/occurrences/{occurrenceId}/complete`, `/discard` | Answer 200 with one optional field, `next_date`: the date of the occurrence the action opened, for a repeating task that has not ended. Nothing describes the occurrence that was closed. |
| `undoOccurrence` | `POST /api/v1/occurrences/{occurrenceId}/undo` | Answers 204 with no body. |
| `listMembers` | `GET /api/v1/members` | Id, name and colour of each member, oldest first; for the editor's person choice. |

- **Today** is today in the household's time zone, from the service's clock. Which list an occurrence is in, and the order inside it, is decided by the service ([[product#Where a task shows on Now]]); the browser never sorts.
- **Time of day.** The time orders and informs, and nothing else ([[product#Time of day]]): which list an occurrence is in, the date checks, the next date and [[#Rolling occurrences forward]] all read the day alone and never the time. Inside a date, entries are ordered by the engine's `schedule.DueMoment(date, time, zone)` (`backend/internal/schedule/moment.go`): the instant of the time on that day, or the start of the next day for a task without one. A time the clocks jump over is due at the instant they jump to; a time that happens twice is due at its first pass. Equal moments are ordered by the time as typed, then by creation, oldest first. It is tested in Paris, Sydney, Lord Howe (a half-hour shift) and Havana, with the host's time zone data and Go's embedded copy. An update that changes only the time is not a schedule change: the open occurrence is kept and nothing is checked again. Nothing is stored, logged or answered about a time having passed.
- **Text.** A title is validated and stored by the same code as a room's name (see "Rooms" above), 1 to 120 characters; the contract accepts up to 600 as sent so that the trimmed length is what counts. Notes are up to 2000 characters (4000 as sent): line endings become LF, runs of spaces are kept, tabs and other control or invisible characters are refused (the joiners only between two visible characters, as in titles), notes of only spaces and line breaks are stored as none, and notes of only invisible characters are refused.
- **Schedule.** The date rule ("today or later") is the scheduling engine's, not rewritten in the service. An update whose schedule equals the stored one is not checked again and leaves the occurrence alone; a different one closes the open occurrence as superseded and opens a new one, in the same transaction, with the one exception the engine knows: changing only the interval or the end date of a task that repeats after completion keeps the open occurrence ([[product#Scheduling details (decided)]]). Completing or discarding an occurrence of a repeating task goes through the engine's `Act`, which gives the next occurrence, one interval after the day of the action, or none when that day would fall after the end date; it is stored in the same transaction.
- **Locks.** Complete, discard and undo lock the task's row and then read the occurrence again; edit locks the row and then reads the occurrence. So two racing requests cannot both succeed. The ceiling of 1000 tasks with an open occurrence is counted under a per-household advisory lock, the tasks lock, waited for at most 2 seconds like the rooms lock (503 `unavailable` past that). Locks are taken in one order: the household's tasks lock, then a task's row, then the row of a room or member it names. Create, edit and undo take the tasks lock first; complete and discard take only the task's row; removing a room takes the tasks lock after the rooms lock and before the room's row, since emptying the room writes its tasks' rows. So none of them can deadlock. Every task write also holds the row of the member acting, at the "row of a member it names" step. Removing a member follows the same order (see [[#Members and invites]]). An undo of an action that opened no next occurrence (a one-off task, or the action that ended a series) counts against the ceiling like a creation; at the ceiling it is refused with `cannot_undo`. An undo that takes a next occurrence back closes one and reopens one, so the ceiling is not checked. The same holds for completing and discarding a repeating task, which is why they still take only the task's row. The clock is read once the locks are held, and the day recorded is that moment's.
- **Undo** is accepted while the action is at most `tasks.undo-window` old (default `10s`; the screen offers it for 6) and nothing has happened to the task since. For an action that opened a next occurrence (found by `follows_id`): that next occurrence is still open, and is the task's latest and only open one; it is deleted, then the occurrence acted on is reopened, in one transaction. The next occurrence being open is what is asked, not that nothing ever touched it: an undo still passes after an edit of only the interval, which keeps it, and after it was itself completed and that completion undone. For an action that opened nothing: the occurrence is the task's latest, the task has no other open occurrence, and the household is under the ceiling. "Latest" is decided by the time each occurrence was created, read from the instance's clock: with several instances whose clocks differ, an undo of an occurrence that is no longer the latest could pass if three actions on one task fell inside the difference. Accepted for now. It clears the recorded action.
- **Refusals.** 401 `not_signed_in` for a write by a member removed at that moment; 404 `task_not_found` (also from the schedule preview given a task), `occurrence_not_found` (the same answer for another household's id, and for a next occurrence that an undo took back while a request about it was waiting for the task's row); 409 `occurrence_not_open`, `cannot_undo` (one code whatever the reason, so the answer says nothing about the occurrence's state), `too_many_tasks`; 422 `invalid_title`, `invalid_notes`, `invalid_schedule`, `invalid_time_of_day`, and `member_not_found` or `room_not_found` for an assignee or room that is not of the household; 429 for writes beyond `tasks.write-rate-per-minute` (default 60) with `tasks.write-burst` (default 20), per member, kept in each instance's memory like the rooms limit; 503 `unavailable` on create, edit and undo when the tasks lock cannot be had.
- **Events and logs.** Every committed change publishes `tasks.changed` (see [[#Real-time events]]). Each state change logs one Info line (`task created`, `task updated`, `occurrence completed`, `occurrence discarded`, `occurrence reopened`) with `task_id` and `occurrence_id` only, plus `next_occurrence_id` on the last three when a next occurrence was opened or taken back.

```mermaid
sequenceDiagram
    participant A as Member
    participant S as Tasks service
    participant DB as PostgreSQL
    participant H as Hub
    A->>S: complete, naming the occurrence
    S->>DB: lock the task's row, read the occurrence again
    alt still open
        S->>DB: mark done (day, member, time)
        opt repeating task that has not ended
            S->>DB: open the next occurrence, following this one
        end
        S->>DB: commit
        S->>H: publish tasks.changed (a bare signal), audience: the household
        S-->>A: 200, with the next date if there is one
    else no longer open
        S-->>A: 409 occurrence_not_open
    end
```

### Rolling occurrences forward

The member-facing rule is in [[product#When a day ends]] and [[product#Miss policy]]; the decisions belong to the scheduling engine's `RollForward`, never to the service. One code path (`backend/internal/service/rollforward.go`) is reached three ways:

| Trigger | When | What it brings up to date |
|---|---|---|
| The job (`RollForwarder`), the diagram below | In every instance: once at start-up, then every `tasks.roll-forward-interval` (default `1m`) | Every household whose day has turned |
| `getNow` and `getUpcoming` (one shared read path; what this section says of `getNow` holds for both) | Before answering, and only when a first read shows something is due; the same steps as one turn of the diagram's outer loop, without the last one | That household's tasks, so nothing stale is shown even if the job is late |
| Edit and undo | Under the task's row lock | That task. Complete and discard of an occurrence that should already be closed answer 409 `occurrence_not_open`; the read that follows brings it up to date. An undo is refused when the next occurrence it would take back is itself due to be rolled forward. |

```mermaid
sequenceDiagram
    participant J as RollForwarder
    participant S as Tasks service
    participant DB as PostgreSQL
    participant H as Hub
    J->>S: run
    S->>DB: households_to_roll_forward() (identity transaction)
    loop each household that is due
        Note over S: take the instance's walk lock for the household
        S->>DB: take one connection, and the roll-forward lock on it
        Note over S,DB: lock not had within 2 seconds: pass this household over, roll_forward_at untouched
        S->>DB: read the household and its open occurrences
        Note over S: decide in memory which tasks are due
        loop each due task, in its own transaction
            S->>DB: lock the task's row, read its open occurrence again
            Note over S: read the clock, work out today, engine RollForward
            S->>DB: close the occurrence, record the missed days, open the new one, commit
        end
        S->>DB: give back the roll-forward lock and the connection
        S->>H: publish tasks.changed, if anything changed
        Note over S: give back the walk lock
        S->>DB: set roll_forward_at: the next day's start, or 5 minutes ahead after a failure
    end
    J->>J: log the summary
```

- **Which households.** `households.roll_forward_at` holds the instant of the household's next day start in its time zone; it is finite, never moves back, and a write is capped at 4 days ahead of the database's clock: the cap bounds a wrong value, it does not bring it back nearer. `households_to_roll_forward()` is a `SECURITY DEFINER` function: no argument, at most 1000 due household ids, soonest first (index on `roll_forward_at`, then id), by the database's clock. It refuses to run inside a household transaction. Unlike the sweep functions under [[#Households and tenancy]], which return a count, it returns ids across households to the application role. That is accepted for now (orchestrator's decision, 2026-12-07): the ids are not secret by themselves, but a separate database role for the job would be tighter, and is its own issue, "Give the roll-forward job its own database role". A new household is due at once. Each household is then handled in its own household transactions, so row-level security is as for any request.
- **Batches.** A run keeps taking batches of 1000 until one comes back short or holds nothing new, up to 100 batches; the next run takes the rest.
- **One walk per household, on one connection.** The job and `getNow` bring a household up to date through the same walk, and callers take turns: inside an instance they queue on a per-household walk lock, waiting at most 2 seconds and holding no connection meanwhile; across instances, the walk takes one connection from the pool and holds a session-level advisory lock on it, the roll-forward lock, asked for without waiting in the database, again and again for at most 2 seconds. Every transaction of the walk runs on that one connection, one after the other, so a walk never waits for a second connection and is never idle inside a transaction; as many walks as the pool has connections cannot block one another. Whoever comes next reads again and finds nothing left to do. A `getNow` that cannot have its turn answers 503 `unavailable` with its own message; the job passes the household over and leaves its `roll_forward_at` alone. When nothing is due, `getNow` takes no lock and writes nothing. Giving the lock back, and rolling back anything uncommitted, get at most 5 seconds; if the lock cannot be confirmed given back, the connection is closed, which frees it. A request timeout shorter than the 2 seconds turns the busy answer into a 504.
- **Lock order.** The instance's walk lock, a pool connection, the household's roll-forward lock, then one task's row at a time, each in its own transaction and let go before the next. Edit, undo, complete and discard take a connection, the tasks lock, a task's row, then a member's or room's row ([[#Tasks and occurrences]], Locks) and never a walk lock or the roll-forward lock, so there is no cycle. One transaction with a savepoint per task was rejected: it would keep every task's row until the end of the walk. The job never changes how many tasks have something to do except by ending one, so the ceiling is not counted.
- **Failures.** A task that cannot be rolled forward is logged at Error and the rest of its household carries on; `getNow` leaves that task out of its answer and never shows it stale. When the walk's connection is lost, the walk stops at the first such error, with one Error line, and `getNow` answers the failure. A household whose visit failed, wholly or for one task, is put off by 5 minutes, not to its next day, so it is tried again and cannot keep the households behind it waiting. Households are served soonest first, so while the job is behind, a household put off goes behind everything that was due before its new time, not exactly 5 minutes later.
- **The day** is worked out from the clock and the household's time zone by the engine's `DayStart` and `DateIn` (`backend/internal/schedule/moment.go`, beside `DueMoment`, which uses them), by walking the zone's periods, so the answer does not depend on which instant a library picks when a local midnight is skipped or repeated by a daylight-saving change: the day turns exactly once. The walk over periods always moves forward and is bounded, with a plain search as its fallback, so it ends whatever the time zone data says. The fallback is not dead code: with Go's embedded time zone data it is the usual path, in zones with daylight saving, on the days around each leap-year turn from 2028-12-30 on. It is tested for 18 zones from 1995 to 2100 with both the host's time zone data and Go's embedded copy. A day that a zone skipped entirely starts where the next one starts.
- **How far it scales.** Households are walked one after another: about 11 database round trips for a household with nothing due, and 6 or 7 more with one writing commit for each due task. Every household is visited once a day, whether or not it has tasks. All the households of one time zone turn at the same instant, so [[product#When a day ends|"within about a minute"]] holds while a time-zone group stays under a few thousand households; estimated from the code, not measured, at about 5,000 households a minute with one task due each. Beyond that, reading Now stays right, since `getNow` walks its own household, and only a Now screen left open over midnight is late. More instances do not make it faster: each takes the same list in the same order, so the others trail the first and make passes that change nothing. And until events travel between instances ([[#Shared cache and channel]]), an open screen hears of the change only from the instance it is connected to. None of this matters for a self-hosted household; for the cloud version the work is in three issues, "Roll households forward concurrently", "Split roll-forward work between instances" and "Deliver live updates between instances".
- **Long absence.** One step per task. The days missed in between, for which no occurrence was ever stored, are written in one insert, for the last 366 days only ([[product#Scheduling details (decided)]]).
- **Clocks.** The job picks households by the database's clock and decides the day by the instance's. If the instance runs ahead, a household is visited a little late. If it runs behind, by even a few seconds at midnight, the instance still works out yesterday, writes the same `roll_forward_at` back, and finds the same households in its next batch; a run ends when a batch holds nothing new, so those households wait for the next run, one interval later. Either way `getNow` still shows nothing stale.
- **Logs.** Info `tasks rolled forward` with `duration_ms`, `households`, `households_failed` and `tasks` when a household was visited, Debug otherwise and for per-household detail; a household that fails is logged at Error and the others still run. No title is ever logged. These counts are operator logs; nothing derived from them reaches a member or an agent ([[product#Principles]]).
- **No way to move the clock.** There is no setting for it (owner's decision, 2026-12-07); time-dependent code receives the time, and the tests around midnight and daylight-saving changes pass it in.
- On shutdown the job is stopped first and waited for at most `http.shutdown-timeout`; past that an Error is logged and shutdown goes on. The job's own database work is bounded (its queries end with its context, the release has its 5 seconds); what can still hold shutdown is older than this job: the waits for the mail, live and clean-up goroutines, and a membership transaction that runs without a deadline.

### Household email confirmation

The member-facing rules are in [[product#Joining and signing in]]. Pending confirmations live in a separate table from households and sign-in credentials. Household routes in the web app and authenticated backend operations still require a member session. The server issues that session only when it accepts the emailed token and the password chosen on the signup form.

Signup and [[#Members and invites|member invitations]] share name validation. A name must have at least one visible character after trimming. Combining marks and private-use characters can accompany a visible character. A name with no visible character receives the localized `422 invalid_name` response.

The token is random, single-use and valid for 24 hours. The database holds its hash. Opening the email link renders the public `/confirm` screen. Its token is carried in the URL fragment. The browser removes the fragment from the visible URL and holds the token in memory until the person submits the form. An explicit submission checks the password for that request, consumes the token and creates the household, owner and session together. Confirming a different signup request requires the password for that request. If the browser presents an active session, confirmation answers with 409 `confirmation_already_signed_in` and leaves both the session and the link usable.

Forced row-level security scopes pending confirmation reads to the token hash presented in an identity transaction. The service checks the password after that transaction ends. A confirmation transaction scopes writes to the new household and the presented hash. It deletes the live pending row and creates the household, first member, credentials and session in one transaction. A failed write rolls back the deletion. A migration-owned function uses the database clock to sweep expired confirmations in batches.

The signup response is the same for an available and an already registered address. A worker looks up the address after the request hands off the message, then sends either a confirmation link or a sign-in link. Each instance queues at most 16 deliveries, including the one in progress. When the queue is full, the request gets the same 503 retry response regardless of the recipient's cooldown. Queued deliveries live in memory. After a restart or failed delivery, the person can request another link once the cooldown ends. The worker allows up to 30 seconds for the address lookup and gives the SMTP send its own configured timeout.

Signup uses the household creation limits for the client's address and network, plus a one-minute cooldown for the recipient. Confirmation limits are 20 attempts per address, 200 per IPv6 /48 and 10 per token per hour. These counters use hashed keys in PostgreSQL and apply across instances. When a wider network limit refuses a request, no narrower counter is allocated. If the counter table is at capacity and the request needs a new recipient counter, the app returns 429 with `Retry-After`. Email uses the signup language, with plain text and simple HTML. Mail settings are required to start `homeganizr serve`. See [[deployment#Mail server]].

```mermaid
sequenceDiagram
    actor Person
    participant Web as Web app
    participant API as Backend
    participant Inbox
    Person->>Web: Enter signup details and password
    Web->>API: Request email confirmation
    API-->>Web: Check your inbox
    API->>Inbox: Send confirmation link
    Person->>Web: Open link and enter signup password
    Web->>API: Submit token and password
    alt Browser already has an active session
        API-->>Web: Keep session and confirmation link usable
        Web-->>Person: Offer to open the signed-in account
        Person->>Web: Open account
        Web->>API: Refresh current session
        Web-->>Person: Open household so the person can sign out
    else Link and password accepted
        API->>API: Consume token and create household and session
        API-->>Web: Set session cookie
        Web-->>Person: Open household
    end
```

### Members and invites

The member-facing rules are in [[product#Members and invites]]. An invite follows the pattern of [[#Household email confirmation]]: a random token sent by email, only its hash stored, carried in the URL fragment of a public screen (`/join`), and exchanged together with a password for a member and a session. It reuses that slice's mail queue and counters.

**Storage.** `invites` is household data under the rules of [[#Households and tenancy]]: row-level security enabled and forced, grants per column and per command. A row holds the household, the token's hash (unique), the email (lower-case), the name, when it was created and last sent, and when it stops working. A household cannot hold two invites for one email (unique on household and email). Besides the household policy, a second policy lets a transaction that has **no** household set read the one row whose token hash it presents; that is the only way the public join request finds an invite, and no code path lists invites or emails across households. Invites whose time has passed are not swept: they stay, shown to the owner as run out, until sent again or withdrawn, and the ceiling below bounds them. Whether a link is still good is decided by the instance's clock.

**Operations.** None is an MCP tool (`x-mcp: false`; [[product#Members and invites]], "Agents"). `listMembers` stays one.

| Operation | Address | Who | Notes |
|---|---|---|---|
| List waiting invites | `GET /api/v1/invites` | Owner | Id, name, email and the time the link stops working. Nothing about whether the email has an account. |
| Invite | `POST /api/v1/invites` | Owner | 201. Refusals: 409 `already_invited`, 409 `household_full`, 422 `invalid_name`, `invalid_email`, 429, 503 `unavailable`. |
| Send again | `POST /api/v1/invites/{inviteId}/resend` | Owner | A new token replaces the old one and the time runs afresh, when the message really goes out (see Limits below). 404 `invite_not_found`, 429, 503. |
| Withdraw | `DELETE /api/v1/invites/{inviteId}` | Owner | 204. 404 `invite_not_found`. |
| Join | `POST /api/v1/invite-acceptances` | Public | Token and password; 201 with the `Me` resource and the session cookie. 403 `cross_origin`, 409 `invite_already_signed_in` (session and link both left as they are), 410 `invite_link_unusable`, 422 `password_too_short`, 429, 503 `unavailable`. |
| Remove a member | `DELETE /api/v1/members/{memberId}` | Owner | 204. 404 `member_not_found`, 409 `owner_cannot_be_removed`, 503. |

- **Owner only.** A member who is not the owner gets 403 `not_household_owner`. An id of another household gets the same 404 as an unknown id.
- **One answer for a link that cannot be used.** Unknown, used, withdrawn, replaced, too old, or for an email that has meanwhile got an account: always 410 `invite_link_unusable`.
- **Nothing tells the inviter whether an email has an account.** The request stores the invite and answers before anyone looks the address up. The mail worker (the confirmation slice's queue: 16 places per instance, a place reserved before any work on the recipient; 503 when full) looks it up afterwards and sends either the link or, to an address that has an account, a short message with no link. Such an invite can never be redeemed: joining re-checks the email inside its transaction. The mail is in the inviter's language, plain text and simple HTML. It carries no text the sender chose (decided after the security review): the inviter is named by their sign-in email address, which was confirmed by mail, the invited person by no name, and the subject names nobody. It states the link's lifetime in whole days, rounded up.
- **The ceiling.** Members and waiting invites together are at most five per household, the number of colour markers. Inviting and joining count them under a per-household advisory lock, the members lock, waited for at most 2 seconds (503 `unavailable` past that), like the rooms lock.
- **Joining** looks the invite up by token hash outside any household, then runs one household transaction for the invite's household: take the members lock, claim (delete) the invite if it is still good, create the member with the first free colour, the credentials and the session. Any failure rolls the claim back.
- **Removing a member** deletes the member, their credentials and their sessions, and publishes `session.ended` to each of their connections, which closes them. Their tasks lose their assignee and the occurrences they acted on lose that name (`ON DELETE SET NULL`); the rows stay. Locks are taken in the order of [[#Tasks and occurrences]]: the household's tasks lock (503 `unavailable`, with the tasks-busy text, past 2 seconds), the rows of the tasks assigned to the member, by id, then the member's row. Occurrences the member acted on lose the name through the cascade without their tasks being locked: the only later change to a closed occurrence is an undo, which needs the tasks lock that the removal holds. (Completing a task that repeats opens a next occurrence that points back at the one just closed; that happens in the completing transaction itself, after it holds the acting member's row, so it runs wholly before or after a removal.) A restrictive row-level security policy on `members` (`members_owner_kept`) makes the owner's row undeletable by the application role whatever the service does; only the household's own deletion removes it.
- **A request racing a removal never answers 500.** Every write that names the acting member holds that member's row (`FOR KEY SHARE`, the lock a foreign-key check takes) before it writes, at its place in the lock order: creating a task after the tasks lock, editing and undoing after the tasks lock and the task's row, completing and discarding after the task's row, signing in before the session is created. So it waits for a removal under way and is then refused: 401 `not_signed_in` for the removed member's own writes, 401 `invalid_credentials` for their sign-in, 422 `member_not_found` for someone assigning a task to them.
- **Limits**, counted in PostgreSQL under hashed keys like the other counters. One household may send one invite message a minute to one address, and `invites.household-mail-limit` (default 20) an hour in all; beyond either the answer is 429 with `Retry-After`. Both are counted per household, so a refusal says nothing about anyone else. Across the whole deployment one address receives at most one invite message a minute: a second one is not sent, silently, as for signup, and the inviter still gets 201 or 200. A token is renewed only when its message really goes to delivery: a "send again" that is not sent leaves the token and its time untouched, so the link already mailed keeps working. (The time shown to the owner then does not move, which can hint that someone else wrote to that address within the minute; accepted.) The order in a request is: the checks that cost nothing (owner, validation, household full, already invited), a place in the delivery queue, the counts, then the household transaction; a refusal after the counts gives them back, so a 503 never uses up allowance. The deployment-wide minute counts tries, not deliveries: it is taken when the request is counted, so a message of another household that was not sent against it stays unsent even if the first request is then refused and gives its count back (accepted: rare, and "send again" a minute later sends it). A message that is not sent still uses the household's own counts. When the counter table is at its ceiling ([[#Households and tenancy]], Limits), a household whose own counter rows do not exist yet is refused with 429, and an address with no deployment-wide row yet is simply not written to; a join needing a new counter row gets 429. Tries at joining are limited like tries at confirming a household: per address, per IPv6 /48, and 10 an hour per token. The link lasts `invites.lifetime` (default 168h).
- **Events and logs.** `members.changed` and `invites.changed` (see [[#Real-time events]]). One Info line per change (`member invited`, `invite sent again`, `invite withdrawn`, `member joined`, `member removed`, and the worker's `invite email sent`), with ids only: never a name, an email or a token.

```mermaid
sequenceDiagram
    actor Owner
    participant API as Backend
    participant W as Mail worker
    actor Person as Invited person
    Owner->>API: invite (name, email)
    API->>API: store the invite, hash of the token only
    API-->>Owner: 201, listed as invited
    API->>W: hand over the message (unless this address was written to within the minute)
    W->>W: does this email have an account?
    alt no account
        W->>Person: mail with the join link
        Person->>API: token and a password
        API->>API: claim the invite, create member, credentials, session
        API-->>Person: signed in
    else has an account
        W->>Person: short mail, no link
    end
```

## Real-time events

- Each WebSocket connection is authenticated and registered under its household, its member and its session.
- Services publish an event with an audience: one session, one member, or the whole household.
- The hub delivers to matching connections. An event about a single thing carries it, so clients update without refetching; an event about a sorted list is a bare signal and the client reads the list again (the table of messages below says which is which).
- The publisher is an interface. In one process it delivers directly; with several instances it goes through a shared channel, without changing the services.
- Clients treat events as hints on top of the HTTP API: after a reconnect they refetch.

What a member sees of this is in [[product#Live updates]]; what a proxy in front of the app must do is in [[deployment#Other requirements]], row "Proxy and live updates". The diagrams below illustrate; the text decides.

The path of a change, from one member's action to the screens that show it. The example is the one change that exists so far, a member's language; a change addressed to the whole household takes the same path with a wider audience.

```mermaid
sequenceDiagram
    participant A as Browser A (the member)
    participant API as Request pipeline and handler
    participant S as Service
    participant DB as PostgreSQL
    participant H as Hub (in this process)
    participant B as Browser B (same member, other device)
    A->>API: PATCH /api/v1/me
    API->>S: update the preferences (language, time format)
    S->>DB: write, inside the household transaction
    DB-->>S: committed
    S->>H: publish me.updated, audience: this member
    API-->>A: 200 with the new Me
    H-->>A: me.updated (the sender gets it too)
    H-->>B: me.updated
    Note over B: checked against the generated schema, then the me entry of the query cache is replaced
    Note over H: connections of other households are never candidates
```

With several instances, the hub's place between service and connections is taken by a shared channel (Valkey, see [[#Shared cache and channel]]); it is not used yet.

The life of one connection, as the browser lives it:

```mermaid
stateDiagram-v2
    [*] --> SignedOut
    SignedOut --> Connecting: the me query says a member is signed in
    Connecting --> Open: handshake accepted (origin, then session), hello received, after a drop every query is refetched
    Connecting --> Waiting: handshake refused or failed, or no hello within 10s, me is refetched
    Open --> Waiting: connection dropped (sleep, network, restart, slow client)
    Waiting --> Connecting: after a growing, jittered delay
    Open --> Open: message checked and applied
    Open --> SignedOut: session.ended, or sign-out in this window
    Waiting --> SignedOut: me answers not_signed_in
    SignedOut --> [*]
```

On the server, a connection ends for one of these reasons: the session was signed out or ran out (found by the publish at sign-out or by the timed check), the client was too slow or missed a ping, a write to it failed, the browser sent a data frame, its session could not be checked three times in a row, or the server is shutting down.

Decided on 2026-12-06 (the owner's choices are marked; the rest are the orchestrator's):

- **One contract** (owner). There is no second contract file. The message shapes are schemas in `components/schemas` of `api/openapi.yaml`: one union, `WSMessage`, told apart by a `type` property, with an explicit discriminator mapping and a single-value `type` enum on each message. Every schema that describes a WebSocket message is named with the prefix `WS` (owner): `WSMessage`, `WSHello`, `WSMeUpdated`, `WSSessionEnded`. No HTTP operation references them, so `api/oapi-codegen.yaml` sets `output-options: skip-prune: true`; without it the Go generator drops them. `mcpgen` walks operations only, so no tool appears for them. Who sends what, and when, is the table below.
- **The endpoint** is `GET /api/v1/live`, declared in the contract (`x-mcp: false`) so it is routed and authenticated like any operation needing a member: the same authenticator, the same session cookie reader. Without a session it answers 401 `not_signed_in` before any upgrade. A request that is not a well-formed WebSocket handshake (a malformed key included) is answered 400 `invalid_request` in the standard error shape and logged as a refusal, and a handshake during shutdown 503 `unavailable`. The per-request deadline and the server's timeouts cover the handshake only: once upgraded, the connection is detached from the request, net/http clears its deadlines, and it runs on a context of its own, so no other route's limits are loosened. HTTP/2 WebSocket is not offered.
- **Origin.** The upgrade is refused with 403 `cross_origin` unless the request's `Origin` is the app's own, by the same rule, and the same code, the cookie reader applies to state-changing requests. The check runs before the session is looked up, so another site cannot even make the server renew a member's session. A request with neither `Origin` nor `Sec-Fetch-Site` passes, as it does for state-changing requests: a browser always sends `Origin` on a WebSocket handshake, so such a request is not from a browser, and the session cookie is still required. A browser sends cookies on a cross-site WebSocket handshake, so this check is what stops another site from opening a member's socket.
- **Server to browser only.** The browser sends no application messages. Anything it sends beyond protocol frames gets the connection cut at once, without a close frame, as soon as the frame's header arrives; its payload is never read, whatever size it announces. The close codes: 1000 when the session ended, 1001 on shutdown, 1011 after three failed session checks; a browser that sent data, a slow client, a missed ping and a failed write are cut without a close frame.
- **Messages.**

  | `type` | Audience | Sent when | Carries |
  |---|---|---|---|
  | `hello` | The connection | First message after the connection opens | The server's version |
  | `me.updated` | One member | The member's own record changed (today: their language or their [[product#Time format\|time format]]) | The member's `Me` resource, as `GET /api/v1/me` returns it |
  | `rooms.changed` | The whole household | A room was added, renamed, moved or removed (see [[product#Rooms]]) | Nothing. It is a signal: the browser reads `GET /api/v1/rooms` again. Messages are published after the commit and nothing orders them, so a list carried in the message could arrive older than the one on screen; a read made after the signal cannot |
  | `tasks.changed` | The whole household | A task was created or edited, an occurrence completed, discarded or brought back (see [[#Tasks and occurrences]]), or tasks were brought up to date by [[#Rolling occurrences forward]] | Nothing. A signal, for the same reason as `rooms.changed`: the browser reads `GET /api/v1/now` again, and `GET /api/v1/upcoming` when that screen is open, and the task open in an editor is marked stale. Carrying nothing also keeps discards out of what is sent |
  | `members.changed` | The whole household | A member joined or was removed (see [[#Members and invites]]) | Nothing. A signal: the browser reads `GET /api/v1/members` again. A removal also sends `tasks.changed`, since the member's tasks lost their assignee. |
  | `invites.changed` | One member, the owner | An invite was sent, sent again, withdrawn or redeemed | Nothing. A signal: the owner's browser reads `GET /api/v1/invites` again. |
  | `session.ended` | One session | The session was signed out, or ran out, or its member was removed | Nothing; the server then closes the connection |

- **The sender gets the message too.** An event goes to every matching connection, the one that caused it included: the same member may have other windows, and applying a message twice changes nothing.
- **Session end on a long-lived connection.** Signing out publishes `session.ended` to that session's connections and closes them. Each connection also checks its session again on a timer (`live.session-check-interval`, default 1m), through the identity transactor like any request, and ends the same way when the session is gone or has run out; this covers expiry and, with several instances, a sign-out handled elsewhere. Opening a connection counts as a use of the session, like any request, and so do the refetches that follow a reconnect (owner's decision: an open window stays signed in); the timed check itself never renews.
- **Tenancy.** A connection holds the tenant context it was opened with. The hub's registry is keyed by household first, and delivery never crosses that key. Anything the socket's code reads from the database goes through the transactors, so the forced row-level security applies as for a request.
- **Limits.** A member may hold `live.max-connections-per-member` (default 10) connections; one more is refused with 429 `too_many_connections`, without `Retry-After`. The whole instance holds at most `live.max-connections` (default 10000); beyond it a handshake is answered 503 `unavailable`, with a Warn at most once a minute. There is no ceiling per household. The 429 reuses the "too many requests" text; a browser cannot read a refused handshake anyway. Each connection has a send queue of 16 messages and a write timeout of 10s; a client too slow to drain it is dropped with a Warn and reconnects. The server pings on a timer (`live.ping-interval`, default 30s) and drops a connection that does not answer. The `live.*` intervals are at least 1s. On shutdown every connection is closed with the "going away" code, before the database pool closes; the write in progress and the close together get 2 seconds, after which the connection is cut. One case takes longer: a connection the server had already decided to end just before the shutdown (a sign-out, say) while a write to a browser that stopped reading was in progress is no longer in the registry, so the shutdown waits for it for at most the write timeout plus those 2 seconds, about 12s; it holds no place meanwhile. **No wait on the browser is unbounded, and none holds a place:** every close exchange is cut if the browser has not answered within 2 seconds; a write waits at most 10s, a ping one ping interval; and a connection gives back its places (the member's and the instance's) the moment the server decides to end it, or within 2 seconds when a `session.ended` is still to be written. A session check has its own timeout, half the interval and at most 10s, and runs apart from the pings. The per-member limit is checked before the instance's, so a member at their own limit gets 429 even when the instance is full. A handshake refused because the instance is full is not logged line by line: the once-a-minute Warn with its count stands for them. A session check that fails for a reason other than the session being gone leaves the connection open until the next check; after three failures in a row the connection is closed without `session.ended`, so the browser reconnects and the handshake decides. The run of failures is logged once at Error, not once a minute.
- **Logging and metrics**, to the standard below: a connection opened and closed at Info with its duration and close reason (ids only), an event and its audience size at Debug, a slow client dropped at Warn. A write that fails because the client went away is normal: the closing line carries the reason. Error is for a message that could not be built or encoded, or a publish that failed inside the server. `homeganizr_live_connections` (gauge) and `homeganizr_live_events_delivered_total` (by message type), never labelled by household.
- **In the browser.** One connection, opened only while a member is signed in. The code is in `web/src/live/`. Reconnects use a growing, jittered delay (1s, doubling to a cap of 30s, each wait drawn between half and all of its step, starting over only once a connection has stayed open 30s after its `hello`), and nothing on screen mentions the connection (owner). An attempt has succeeded once it has opened and received a valid `hello`; one that closes first, or has not got there within 10s, is closed and counts as failed. After any drop or failed attempt, the next `hello` marks every query stale once and the ones on screen are refetched. Since the delays only start over after 30s of staying open, a server that accepts and drops, at any rhythm, cannot cause refetches more often than the growing delays. Stopping a connection detaches its handlers and closes its socket at once, whatever its state; a new connection never waits on an old one. When an attempt fails, only the `me` query is refetched, since a browser cannot see why a handshake was refused; `not_signed_in` there shows sign-in as usual and stops the reconnects. On `session.ended` the cached data is dropped and sign-in is shown. `me.updated` replaces the `me` entry of the query cache (`applyMeUpdated` in `web/src/session/queries.ts`); the language follows from it, and a pending language choice on this device still wins until the server confirms it. Two mechanisms order what reaches the `me` entry (same file). First, a **session epoch**: a counter that goes up on sign-in, household creation and every end of a session. A `me` read, a save's success or refusal, a sign-out's success or failure and the live connection each note the epoch when they start and do nothing if it has changed when they finish, so nothing from one session, or one member, lands in another. The same holds for an answer `not_signed_in`: it ends the session only if its request was sent in the session that is still open. A `me` read that finds a different member than the cache holds means the cookie now belongs to someone else (another tab signed in): it starts a new session, dropping the member's data and any pending choice before the new `me` is stored. A save answer or a live message about another member is ignored. Second, within one epoch, three rules. Newer wins: every snapshot from the server advances a revision counter, and a read or a save answer that started before a later snapshot arrived is not applied (a save answer too old to apply still confirms the pending choice and still counts as newer than any read in flight). When a save's answer cannot be ordered against a read, or arrives after a newer snapshot naming another language, `me` is read once more, so the screen ends on what the account holds. Pending wins: every snapshot from the server (live message, refetch, save answer) has its language replaced by this device's pending choice for that member. Confirmed by the server: any snapshot carrying the pending language ends the pending choice at once, so a lost save answer cannot leave it masking later changes from other devices. A sign-out in this window is recorded when the request starts, so its own `session.ended` cannot be mistaken for a session ended elsewhere; and signing in or confirming a new household waits for this window's sign-out request to settle, because that request's answer clears the cookie; the sign-out request is given up after 10s, which counts as settled. Sign-in and household confirmation share one slot (`useCookieRequest`). The slot admits one cookie-setting request at a time. One test, `web/src/session/orderings.test.ts`, runs the orders of a modelled set of these events (about 24,000 cases) and checks the invariants at the end, among them that once nothing is in flight the screen shows what a fresh read returns, plus any pending choice; it does not model everything (real request timeouts, cookies replaced between tabs), which have tests of their own; a new kind of event is added there. The Vite development proxy forwards WebSocket upgrades on `/api` and keeps the page's own `Host` and `Origin`.
- **Validation in the browser** (owner). Each incoming message is checked against a Zod schema generated from the contract by `@hey-api/openapi-ts`, using only its Zod plugin, as part of `mise run generate` and covered by `check-generated`; its version is pinned exactly, because it is before 1.0. The schemas are written for `zod/mini`, the small build of Zod (about 9 kB gzipped added to the app, against about 27 kB for the full one), into `web/src/api/gen/zod.gen.ts`; the generator's settings are in `web/scripts/zod.config.mjs`. Schemas are never written by hand beside the contract. A message that fails the check, or whose `type` this build does not know, is ignored and passed to `reportError`; it never reaches screen code. Ordinary API responses are not validated. Forms will use the same generated schemas; that is its own issue.
- **New version.** The app's build carries its version; `hello` carries the server's. When both are release versions and they differ, the shell shows the "new version" note of `product.md`. Once shown, the note stays until the page is reloaded, whatever a later `hello` says, and across sign-out. A development build, or a server without a release version, never shows it. A release version is `vX.Y.Z` or `X.Y.Z` exactly; a build between tags, a dirty tree, a bare commit hash and `dev` are not. The web build takes its version from `HOMEGANIZR_VERSION` when set, otherwise from the same `git describe` the backend build uses; the development server always runs as `dev`. The note can be seen on the component sheet.

## Secrets

- Configuration comes from environment variables. The repository holds only an example file with placeholder values.
- A deterministic secret scanner (gitleaks) runs as a pre-commit hook and again in CI on every push and pull request.
- The hook is active only after `mise run setup`, and `git commit --no-verify` skips it. The CI scan runs after the push. The check that blocks a secret before it reaches GitHub is GitHub's own push protection, which is enabled on the repository.
- Development defaults (`homeganizr` for PostgreSQL, `admin`/`admin` for Grafana) are accepted by the owner for local tools. Every port is bound to localhost, and [[deployment]] forbids reusing them.
- Migrations take an advisory lock, so running them from several places at once is safe, and give up after 5 seconds if a table they need is locked, rather than stalling the app.

## Theming

- Two levels of CSS variables: palette variables (raw colours) and semantic variables (action, state, focus, surface, text) that point at the palette.
- Components use semantic variables only, never raw colour values. A test (`web/src/styles/tokens.test.ts`) fails on any raw colour in a component style: hex, named colours and colour functions alike, and on any variable that is not defined.
- The component sheet at `/components` is a development tool: it is loaded lazily and is not part of the production build. The server health readout lives there, not on the app screens.
- A colour variant is a block that redefines palette variables. Shapes, depth and type stay the same across variants.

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

## Shared cache and channel

Valkey (the open-source fork of Redis) runs in the compose file. It is the intended backing for the cache layer and for delivering events between several backend instances. Nothing depends on it yet: the cache stays a pass-through and events are delivered in-process until there is a need.

## Logging

Built to this standard across everything that exists (start-up and shutdown, configuration, the request pipeline, handler and repository layers, migrations, the connection pool, MCP). Sign-in, household creation, sign-out, pauses for too many wrong tries and the clean-up timer are logged to the table below. Every later slice arrives logged. The examples in the table describe the standard: those for features not built yet (tokens) are not logged yet. The roll-forward job logs as [[#Rolling occurrences forward]] says.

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
- **Repositories.** The generated query-log layer (see "Repository layers and their generator") logs each call at Debug and a `slow query` Warn over `database.slow-query-threshold` (default `200ms`). There is no database driver tracer: SQL text and arguments are never logged.
- **Start-up and shutdown.** Start-up logs the effective configuration, the database pool's limits, the repository chain as wired, each listener with its address, then that it is ready. Shutdown logs the signal, the start of the drain, each component stopped, and completion. A command that fails logs one Error with the cause and exits with a non-zero status. A start-up interrupted while it waits for the database is not a failure: it logs an Info line and exits cleanly.
- **Secrets are masked by type.** Database and Valkey addresses have the type `config.DSN`, which never shows its raw value, however it is printed: it prints without user or password (an address whose user or password part is ambiguous is hidden whole), with query values only for a few harmless keys such as `sslmode`, and is hidden whole when it cannot be parsed with confidence or carries a query key it does not know. A unix-socket address prints with its socket path hidden. An address that is ambiguous (a `#`, an `@` in the database path, a query parameter without `=`) is refused at start-up, naming the setting and never the value; every `DSN` field is checked, map keys included. The configuration logs itself field by field, and a test fails when a field is added that is neither a masking type nor on the list of fields known to be harmless. A kind of field the code cannot classify is masked, and so is any text inside a list or a map, keys included.
- **Errors carry no content either.** "Never content" wins over "the wrapped chain". The `error` attribute is built from an allowlist: text written by this project's own code (a generator, `backend/tools/errgen`, lists the constant text of every error the project creates), a few safe standard errors such as a cancelled context, and a fixed description for each known kind. A PostgreSQL error is its error code, constraint, table and column; a connection error is a fixed text with host, port and database, never the user or the password. A system error number, a network operation and a system call are described by name, without any address. The message of any other library error is replaced by `detail hidden` and its Go type, because such messages can quote the value they refused. In the project's own error texts, whatever was formatted in with a verb other than `%w` shows as `[value hidden]`, numbers included; a library error that happens to have the shape of one of our texts is treated the same way. Error types defined in the project are trusted to print themselves, so they must carry only field and parameter names. A consequence for developers: put ids in log attributes, not in error text.
- **Migrations** log each migration applied or rolled back, a summary after `up` and `status`, a Warn when they wait for the advisory lock or give up on a lock, and an Error naming the migration that failed. `migrate status` still prints its table.
- **The scheduling engine** stays free of logging, being pure; the services that call it log its decisions.
- **Not logged on purpose:** scrapes of `/metrics`; the generated cache pass-throughs (cache hits and misses are logged when real caching exists).
- **Tests assert the log lines that matter**, through the capturing helper in `backend/internal/logtest/`, including that a rejected value or a secret is absent from the log.
- **In the web app**, every unexpected error goes through one function, `reportError` in `web/src/lib/report-error.ts`: render errors (a top-level error boundary), uncaught exceptions, unhandled promise rejections, and failed queries and mutations. In development it writes to the console; in production it does nothing yet, and it is the single place errors would be shipped from. The error boundary shows no fallback screen yet: that needs a design and translated text, and is tracked as its own issue, "Show a fallback screen when the app crashes". Once the API has its own error type, `reportError` logs that error's name, status and code and not the whole value. A failed query or mutation is reported only when it is unexpected: an answer the server made on purpose for the person (a 4xx, carried as `ServerMessage` with its status and translated message) is shown, not reported.

## Translations

Built for everything that exists today. Every later slice arrives translated.

Every piece of text a person reads is translated, in the app and from the server.

| Where | How |
|---|---|
| Frontend | i18next with react-i18next. One JSON catalogue per language in `web/src/locales/`, bundled with the app; keys are typed from the English catalogue. No literal text in components: the ESLint rule `i18next/no-literal-string` fails on literal text in JSX and in every JSX attribute except a list of attributes that never hold language (`className`, `variant`, `href`…). In plain TypeScript it catches only direct cases such as assigning a literal to `document.title`; a string kept in a variable and shown later is not seen, so text never lives outside the catalogue. Plurals use i18next's plural keys. |
| Dates and numbers in the browser | Weekday names, month names and numbers come from the browser's `Intl`. The arrangement of a date is set per language in `web/src/i18n/format.ts`, so that the app and the server write a date the same way: English is day-first without commas ("Saturday 12 December 2026"), French writes "1er" for the first of the month, Spanish has no comma after the weekday. No component formats a date or number by hand. |
| Backend | go-i18n (`github.com/nicksnyder/go-i18n`) with `golang.org/x/text/language`. One TOML catalogue per language in `backend/internal/i18n/locales/`, embedded in the binary and loaded once at startup; a catalogue that does not load stops the program. Message ids are constants in `backend/internal/i18n/messages.go`. |
| Which language | The member's saved preference; before sign-in, or if none, the request's `Accept-Language`; otherwise English. The language travels in the context. Until members exist, only `Accept-Language` is used: the app keeps the chosen language as a device preference (browser storage, key `homeganizr.language`; first visit: the browser's languages) and sends it as `Accept-Language` on every request. A query for server-made text has the language in its key; when the language changes, the entries whose key is marked `follows` are refetched (see "Frontend data"). `Accept-Language` is read entry by entry: an unreadable entry is skipped, and a header over 1024 bytes or 20 entries is not read further. |
| API errors | Carry a stable `code` for programs and a `message` translated for people. Log lines stay in English and never carry the translated text. |
| Times of day | A time travels as `HH:MM` on a 24-hour clock and is written for people in the member's [[product#Time format\|time format]]: `h12` ("8:00 AM") or `h24` ("20:00"). The choice is stored in `members.time_format`, a nullable column limited to those two values, written under the same row-level security and per-column grant as the member's language. The member's record carries `chosen_time_format`, absent until they choose, and `time_format`, the one in effect: the chosen one, or the language's (12-hour in English, 24-hour in French and Spanish; `service.EffectiveTimeFormat`). The server writes the time into the schedule sentence with `schedule.DescribeAt`; the browser writes the time on a row with one function in `web/src/i18n/format.ts`, the same way. `PATCH /api/v1/me` takes `language`, `time_format` or both (`AccountService.UpdatePreferences`). There is no way back from a chosen format to following the language (orchestrator's decision, 2026-12-07): choosing the other key does the same. |
| Schedule sentences | `schedule.Describe`, `DescribeAt` (the sentence with a time of day), `Note` and `LongDate` take the language. Each schedule pattern is a whole message, plural on the interval, so that "every month" and "every 3 months" can be two different sentences in a language ("Le 15 de chaque mois." and "Le 15 du mois, tous les 3 mois."). Weekdays have three forms in the catalogue: as in a date, repeating ("le lundi"), and plural ("lundis"). A schedule the engine refuses carries a stable reason and a translated message. |
| Fallback | A text missing in a language is shown in English. A text built from several messages, such as a schedule sentence with its "Until …" sentence, falls back as a whole: never half in each language. |
| MCP | Tool names and descriptions stay in English, since they are read by agents, and so do JSON-RPC protocol errors. Text returned inside results follows the language of the request, the same way as the API. |
| Checks | Missing or unused text fails the build. Frontend: `npm --prefix web run i18n:check`, also run by the web tests, fails on a key missing from a language (including the plural forms that language needs), a key that English lacks, a key no code uses, a key built at run time, a translation whose variables or tags differ from English, and a call that does not pass the variables or the count its text needs. A translation identical to the English is listed as a warning. Backend: tests in `backend/internal/i18n` fail on a missing id or plural form, an id English lacks, an id no code uses, and a translation using a placeholder its message does not offer; ids are Go constants, so none is built at run time. Both run under `mise run test` and in CI. |

English is the source language. French and Spanish ship with it (owner's decision, 2026-12-05).

Translating is a role of its own (`translator`, see [[workflow#Agents]]): after each piece of work it lists the missing keys, looks at the screen each text appears on, and chooses the translation in that context. Developers add the English text and the key; they do not translate. When a developer renames a key or message id, the translated text moves with it; when the meaning changes, the old translation is removed so the check reports it. The terms chosen for each concept are in `web/src/locales/GLOSSARY.md`, for the app and the server.

## HTTP server rules

- The public HTTP router sets `Cache-Control: no-store` on responses for `/api` and paths under `/api/`, including refusals and errors.
- Every request gets a server-generated request id; an incoming `X-Request-Id` is ignored.
- The server sets read, write and idle timeouts, a header size limit (64 KiB), a body size limit (1 MiB) and a per-request deadline (15 s). All are configuration (`http.*`).
- In-flight requests are allowed to finish on shutdown, up to the shutdown timeout.
- A panic is logged with its stack, counted, and answered with the standard error shape.
- A request its client cancels is not an error: its request line records status 499 at Info and the detail goes to Debug.
- Errors sent to clients never carry internal detail; the detail goes to the log. A validation error names the field and the rule it broke, and never echoes the schema or the rejected value.
- A request that fits the contract but that a domain rule refuses is answered with 422 and a code of its own (`invalid_schedule` for a schedule the engine refuses). 400 is for a request that breaks the contract or cannot be decoded. A 422 message may restate a value the server parsed and formats itself, such as a date; it never repeats raw request text.
- Where the contract says integer, a whole number written with a zero fraction (`1.0`) is accepted.
- Request bodies are JSON only. A body with any other content type is refused with 415, and generation fails if the contract declares a non-JSON request body. This is what guarantees the handler receives exactly the value that was validated.
- JSON keys must match the contract exactly, including case. The strict decoder refuses, with 400: a key that matches a contract property only loosely (case, Unicode folding, `-` and `_`), duplicate keys, anything after the first value, invalid UTF-8, numbers out of range, and nesting deeper than 64.
- The database pool sets a statement timeout and an idle-in-transaction timeout (`database.*`), and the server refuses to start if the database is unreachable: the startup check retries an unreachable database, with a growing pause, and gives up after 10 seconds. A database that says it is starting up or shutting down is retried too. Any other error answer, such as a wrong password, is not retried.
- A request still running at its deadline is logged at Warn, and answered with 504, in the standard error shape with the code `timeout`, if its handler has not answered yet.
- A shutdown that has to cut requests off at the shutdown timeout logs a Warn and still exits cleanly.
- Storage code keeps PostgreSQL `date` values as `pgtype.Date`; repositories convert them to the engine's `schedule.Date`.

## Local tooling

Nothing is installed globally on a developer's machine.

- **mise** pins and provides every language runtime and command-line tool (compiler, code generators, secret scanner), from a `mise.toml` at the repository root. It also holds the project's task commands.
- **Docker** runs every service the app depends on (the database first) through a compose file.

A new contributor needs only mise and Docker to build, generate, test and run the project.

Notes:

- Migrations are embedded in the binary and applied with `homeganizr migrate up`. The goose command-line tool is kept only for creating new migration files.
- The secret scan covers the working tree and the history reachable from `HEAD`, not every git ref, because local tooling keeps private refs that are never pushed.
- `mise.lock` pins tool versions and records checksums for downloaded tool artifacts where supported. CI actions are pinned to commit hashes.
- `mise run govulncheck` scans the backend Go module against the official Go vulnerability database and fails when the code reaches a known vulnerable symbol.
- Playwright's browser is downloaded into `web/node_modules` by `mise run e2e:install`; `mise run e2e` starts the database and runs the browser tests against a real backend that Playwright starts on free ports (plus a second one with household creation closed), so it needs Docker and Go. The backends run with the restricted application role, against a scratch PostgreSQL database and a Valkey database of their own, which `web/scripts/e2e.mjs` creates and migrates at the start of a run and drops at the end, so the tests never touch development data. A spec may write to that scratch database directly when the app offers no honest way to reach a state: the tasks specs move a task's date back with SQL to see "Still open", since the app refuses a date in the past and the backend has no test clock. For the new-version note, the run also builds the web app once as a release into a temporary folder and serves it beside a backend started with another release version (`web/e2e/serve-release.mjs`). Each test comes from its own made-up network address, through the trusted loopback proxy's `X-Forwarded-For`, so the per-address limits do not make tests depend on each other; and `mise run screenshots` captures screens at 375px and 1280px into the ignored `web/screenshots/` folder. It uses a scratch database and reads the confirmation link from Mailpit. The screenshot script can also run against an existing app with `SCREENSHOT_URL` and a test account supplied in `SCREENSHOT_EMAIL` and `SCREENSHOT_PASSWORD`. It captures confirmation states in scratch mode.
- Fonts are bundled with the app from npm packages; nothing is loaded from Google at runtime.
- **Worktrees are independent.** Ports, the Compose project name and the URLs built from them come from variables: defaults in `mise.toml`, overrides in `.env`. In a linked git worktree, `worktree:env` (run by `mise run setup`) derives the project name from the folder plus a hash of the full path (`homeganizr-<folder>-<hash>`) and a block of ten ports from a hash of the path, skipping blocks that are busy or reserved in another worktree's `.env`, and keeps them across runs. The managed block sets the loopback metrics address from the assigned metrics port, so it takes precedence over an inherited address. The block records its path and owns its variables: a copied or damaged block is regenerated, and earlier assignments of those variables in `.env` are commented out. In a worktree, every task that uses Compose or the ports goes through `worktree:guard` and refuses until the block is valid, so a worktree can never fall back to the main checkout's project. The tool is `backend/tools/worktreeenv`. Vite uses a strict port only when `WEB_PORT` is set. The main checkout keeps the default ports. `mise run worktree:clean` removes a worktree's containers, network and volumes; `db:down` stops only the current checkout's services.
- The observability stack is one shared set, started from the main checkout with `obs:up`. It scrapes and collects logs from the main checkout only; a worktree's backend is not in Grafana.
- Tests that need PostgreSQL skip when none is reachable; run `mise run db:up` first. CI starts a PostgreSQL service, and there (`CI=true`) a test that cannot reach it fails.
- `mise run test` runs the Go tests through gotestsum (`gotestsum --format pkgname -- ./...`), with the same `go test` flags and database settings as a plain `go test ./...`. To run a subset, call it directly from `backend/`, with `go test` arguments after the `--`: `gotestsum -- ./internal/schedule/... -run TestName`.
- CI runs the same task. There, gotestsum also writes a JUnit report and a JSON log (through `GOTESTSUM_JUNITFILE` and `GOTESTSUM_JSONFILE`, outside the checkout); the job summary shows the totals, any failed tests and the slowest tests, and the JUnit file is kept for 7 days as the `go-test-report` artifact.
- Go's module cache and npm's cache stay in their default locations in the home directory. They are caches, not installed tools.
- The backend on the host and the backend in a container (compose profile `app`, needed for its logs to reach Loki) both use port 8080; run one at a time.

## Open decisions

None at the moment.

## Decided

| Decision | Choice | Date |
|---|---|---|
| Database | PostgreSQL | 2026-12-05 |
| Frontend framework | React with TypeScript, built as a single-page app | 2026-12-05 |
| Secret scanner | gitleaks, as pre-commit hook and in CI | 2026-12-05 |
| Backend language | Go. TypeScript and Rust were considered; C# was ruled out. | 2026-12-05 |
| Frontend data management | As described in "Frontend data" below | 2026-12-05 |

## Stack

| Concern | Choice |
|---|---|
| Command line and configuration | Cobra and Viper. Subcommands `serve`, `migrate`, `version`. |
| HTTP server | Go standard library `net/http` with the chi router |
| Server code generation | oapi-codegen, strict-server mode, from `api/openapi.yaml` |
| Request validation | kin-openapi's `openapi3filter`, called from the request pipeline against the operation the router matched, with the project's strict JSON decoder. Same document as the generated code. |
| MCP | `github.com/modelcontextprotocol/go-sdk`; tools generated from `api/openapi.yaml` |
| Database access | pgx v5 with its connection pool; sqlc generates typed Go from SQL queries |
| Migrations | goose, plain SQL files |
| WebSocket | `github.com/coder/websocket` |
| Logging | `log/slog` from the standard library, JSON output |
| Translations | go-i18n on the server; i18next with react-i18next in the browser |
| Identifiers | UUID version 7, `github.com/google/uuid` |
| Passwords and sessions | argon2id from `golang.org/x/crypto`; sessions and access tokens as random opaque values stored hashed in PostgreSQL. No JWT. |
| Scheduling engine | Written in the project on the standard `time` package. No recurrence library: the rule set is small and "repeats after completion" is not something those libraries model. |
| Process lifecycle | `golang.org/x/sync/errgroup` |
| Valkey client (when needed) | `github.com/valkey-io/valkey-go` |
| Go tests | Standard `testing` with `github.com/stretchr/testify` (assert and require); testcontainers-go for tests against a real PostgreSQL |
| Go test runner | gotestsum, a wrapper around `go test`, pinned in `mise.toml`. It prints one line per package and groups failures at the end, and writes the JUnit report CI publishes. |
| Go lint | golangci-lint |
| Frontend routing | React Router |
| Frontend styling | Plain CSS with variables, in CSS modules. No component library. |
| Frontend tests | Vitest with Testing Library; Playwright for browser tests, run in CI on `main` and on a pull request when asked with the `run-e2e` label |
| Fonts | Self-hosted through `@fontsource` (Bungee, Silkscreen, Atkinson Hyperlegible); nothing is loaded from a third party at runtime |
| Frontend build | Vite, React, TypeScript |
| Client code generation | openapi-typescript for types, openapi-fetch as the typed client |
| Runtime validation in the browser | Zod, with schemas generated from `api/openapi.yaml` by `@hey-api/openapi-ts` (Zod plugin only, version pinned exactly). Used for WebSocket messages; forms later. |
| Server data in the browser | TanStack Query |
| Tools and tasks | mise (`mise.toml`) |
| Services | Docker compose (`compose.yaml`): PostgreSQL, Valkey, Grafana, Loki, Alloy, Prometheus |
| Metrics library | `github.com/prometheus/client_golang` |
| Git hooks | `.githooks/`, enabled by `mise run setup` |

## Repository layout

| Path | Contents |
|---|---|
| `api/openapi.yaml` | The API contract. Edited first, always. |
| `backend/cmd/homeganizr/` | Program entry point and wiring. |
| `backend/internal/api/gen/` | Generated server code. Never edited. |
| `backend/internal/handler/` | Implements the generated server interface. |
| `backend/internal/service/` | Business rules. |
| `backend/internal/schedule/` | The scheduling engine: pure functions, no I/O. |
| `backend/internal/store/` | Everything about storage (owner's layout, 2026-12-05). The package itself holds the repository interfaces and domain types; services and handlers import only this. |
| `backend/internal/store/postgres/` | Repository implementations; `gen/` holds sqlc output, never edited. Imported only by the wiring and by tests. |
| `backend/internal/store/cache/` | Cache wrappers around repositories (pass-through). |
| `backend/internal/store/querymetrics/` | Query-metrics wrappers around repositories, generated; the shared collectors are hand-written. The metric and its label keep the word `repository`. |
| `backend/internal/store/querylog/` | Query-log wrappers around repositories, generated; the shared `QueryLog` they call is hand-written. The log field and message keep the word `repository`. |
| `backend/internal/observability/` | The logger, the request id, the shared log keys, HTTP metrics. |
| `backend/internal/logtest/` | Test helper that captures log lines so tests can assert them. |
| `backend/internal/api/` | The request pipeline shared by HTTP and MCP: validation, exact property names, error answers. |
| `backend/internal/mcp/` | MCP server and tools. `fixture/` holds the test contract and its generated code. |
| `backend/tools/repogen/` | The repository-layer generator. |
| `backend/tools/mcpgen/` | The MCP tool generator. |
| `backend/tools/errgen/` | Lists the project's own error texts, for the allowlist that decides what an error may show in the log. |
| `backend/internal/config/` | The typed configuration struct, loaded by Viper. |
| `backend/internal/tenant/` | The tenant context. |
| `backend/internal/auth/` | The authenticator: from a carried proof to a member of a household. |
| `backend/internal/clientaddr/` | The client's network address, with trusted proxies. |
| `backend/internal/events/` | Event publisher and WebSocket hub. |
| `backend/db/migrations/`, `backend/db/queries/` | SQL migrations and sqlc queries. |
| `web/` | The React app; `web/src/api/gen/` holds generated client types, never edited. |

## Frontend data

| Kind of state | Where it lives |
|---|---|
| Server data (tasks, occurrences, rooms, members) | One query cache (TanStack Query), filled through the client generated from the OpenAPI document. No second store holds a copy, with one small exception: the session code keeps the last `me` the server sent beside the cache, to roll a refused language choice back to. |
| Live updates | One WebSocket connection. Each typed event patches or invalidates the matching entries of the query cache. After a reconnect, everything is refetched. |
| Member actions (complete, discard, undo) | Sent to the server at once and shown at once as an intent laid over the cache (the cache itself is never written by hand), replaced by what a refusal means if the server refuses. Undo is a second call that reverses the first. |
| Any button or form that sends a request | One press, one request (owner's rule, 2026-12-06). A fast double click, Enter pressed twice, or Enter then a click sends exactly one request: the control guards synchronously (a ref set on submit, cleared when the request settles), because a pending flag read from render state is still false when the second press arrives. Each such control has a test that presses twice and counts the requests sent, and the browser tests do the same with a real double click. |
| Filters and current view | The URL, so that back, reload and shared links work. |
| Form input | Local to the form until saved. |
| Who is signed in | The `me` query (`GET /api/v1/me`), and nowhere else. Signed-out visitors can use sign-in, create-household, email confirmation and the join screen of an invite (`/join`). The household routes require a signed-in member. Any answer `not_signed_in` drops the cached data and shows sign-in; signing out clears the cache, and a sign-out that fails says so and leaves the member signed in. Signing in or confirming a new household cancels any `me` request in flight and clears member data left from before. The `me` query is exempt from the refetch that follows a language change, since saving the language is itself a change to `me`. |
| Device preferences (the language before sign-in; later: colour variant) | Browser storage. A signed-in member's language is saved with their account (`PATCH /api/v1/me`, sent so that leaving the page does not cancel it) and copied to the device. Until the server confirms, the choice is kept on the device as pending for that member: on the next load a pending choice wins over the account's language and is saved again. Signing out or signing in clears it. The [[product#Time format\|time format]] is not a device preference: it exists only for a signed-in member, is saved with `PATCH /api/v1/me` and read from `me`. |

How queries are organised (owner's decision, 2026-12-06):

- **Queries live in their own files, never in components.** Each feature has a queries file, `web/src/<feature>/queries.ts` (today `session`, `health`, `schedule`, `rooms`, `tasks`, `members`, which also holds the owner's invites), that defines its keys, its query options (built with `queryOptions`) and its mutations, with unit tests of its own. A component imports a hook or an options object; it never writes a key, a fetch function or a cache update.
- **Nobody writes a key by hand.** Keys come from the feature's key factory, which screens, mutations and the live connection all import.
- **A key states what it is.** Whether an entry belongs to the signed-in member (and is dropped at sign-out) and whether it depends on the language (and is refetched when the language changes) are stated by the key's shape, not guessed from its contents or kept in a list of exceptions. Every key is `[scope, language, name, ...parameters]`, built only by `memberKey`, `publicKey` or `sessionKey` in `web/src/lib/queryKeys.ts`. The scope is `member` (dropped at sign-out, sign-in and household confirmation, by `removeMemberQueries`), `public` (survives) or `session` (who is signed in: the `me` entry, set by hand). The language part is a language code when the question itself carries the language, `follows` when the entry must be refetched after a language change (by `refetchFollowingQueries`), or `any` when the answer holds no server-made text. A change of the member's time format refetches the `follows` entries too, since the schedule preview's sentence carries a time written in that format; the preview's own parameters carry the time as `timeOfDay`. The `me` entry is `["session", "any", "me"]`, which is what exempts it from the refetch after a language change. The schedule preview is a member entry.
- **One place maps live messages to the cache**, `applyMessage` in `web/src/live/applyMessage.ts`: a single switch that does not compile when a message type is left unhandled. It patches an entry when the message carries the whole resource and the entry is a single thing, and invalidates when the entry is a filtered or sorted list, so ordering rules stay on the server. Applying a message twice changes nothing, and while a mutation on an entry is in flight the local value wins. Rooms follow the list rule (`web/src/rooms/queries.ts`): the `rooms` entry only ever holds what `GET /api/v1/rooms` returned and is never patched. `rooms.changed`, and every add, rename or removal once it settles, invalidates it; invalidating cancels a read already in flight, so the read that lands always started after the last signal. Invalidating first cancels any read in flight by hand, because the library would otherwise reuse a first read that has no data yet. Add, rename and remove are attempted even when the browser says it is offline (`networkMode: "always"`), so they fail at once into their plain note instead of waiting and firing later on their own; their busy state ends when the write answers, not when the list has been read again. A reorder made on this device is shown as an overlay on the server's list; it is sent only after 300 ms without a new move, so holding an arrow key on a handle is one request and not thirty (the server limits room writes per member), and presses made while a request is pending fold into one next request. A waiting order is sent at once when the House screen is left or the page is hidden. Reads are numbered as they start: once the server has confirmed an order, the overlay stays only until a read that started after that request was sent has landed, and a failed read never removes it, so the screen never falls back to an order older than one the server gave. A refused or failed reorder drops the pending order, with a plain note that goes away at the next successful action on the list or the next fresh read. The removal dialog closes by itself when the room it asks about has been removed elsewhere. While an add, a rename or a removal is waiting for its answer, its field and keys are busy (read-only, `aria-disabled`) and the removal dialog stays open, so an answer always belongs to the draft on screen. The reorder queue belongs to the session (it checks the session epoch before each send and after each answer), not to the screen, so leaving House and coming back, or signing out, cannot let an old answer land. An open rename form keeps what was typed when the list is read again.
- **Upcoming shares Now's write layer** (`web/src/tasks/queries.ts`, `web/src/screens/Upcoming/`). Its entry (`upcoming`, beside `now`) holds only what `GET /api/v1/upcoming` returned, and is invalidated by the same things as Now's: `tasks.changed`, `rooms.changed`, a save, every write, focus and reconnection. A pending complete, discard or undo records which screen it was made on, so the row is kept in place on that screen for its Undo period, by the same intents and the same `useUndoWindow` as Now. The entry is dropped when the member leaves the screen, so an old copy is never shown on return. The server orders and groups; the browser joins each entry to its task (`joinUpcoming`) and works out headings and the small calendar from the dates it is given, as calendar days (`web/src/lib/days.ts`), never from the device's clock or time zone. A day sent by the server is always formatted in UTC, on Upcoming, on Now and in the editor's preview, so a device far from UTC cannot show the day before or after. Three rules hold across the two screens. An intent is forgotten only once every kept snapshot, Now's and Upcoming's, comes from a read that started after its last write; otherwise a task shown on both (a deadline task) could come back on the screen that had not been read again (`web/src/tasks/crossScreen.test.tsx`). While an undo applies, the occurrence its action opened (the task's occurrence on the date the server's answer gave as `next_date`) is taken back in what is shown: a calendar task's following date is a plain row again, another task's next row is hidden, so a task never shows two rows that can be acted on; no other occurrence of the task is touched, so a replacement made by an edit elsewhere stays, and once the action has been answered the old row is not put back beside such a replacement. The answer gives a date, not an identity, which leaves two brief gaps until the next read (a read landing between Undo and the answer to the action itself, and a replacement on that very date); they have their own issue, "Complete and discard answers name the next occurrence by its identity". And a row is named on its date from how it was last drawn (`web/src/screens/Upcoming/rowNames.ts`): an occurrence keeps its name through its Undo window, and a task's row that is not waiting keeps its task's name, so a projection that becomes the open occurrence, or turns back, is the same row and keeps the keyboard's focus; two rows shown at once never share a name. A link to the editor carries whether the router matched Upcoming (`useEditorLinkState`); the editor never works it out from the address.
- **Now follows the list rule too** (`web/src/tasks/queries.ts`). The `now` entry only ever holds what `GET /api/v1/now` returned; reads are numbered as they start, and what this window has asked for (complete, discard, undo) is laid over it as an intent per occurrence. `tasks.changed` invalidates the entry, the task entries and the schedule previews made for an existing task (so the dates an open editor shows follow a completion made elsewhere; what is typed in the form is still never replaced); `rooms.changed` invalidates it as well, since a renamed or removed room shows on its tasks. While a write about an occurrence is waiting or on its way, its intent wins over any snapshot; once the last one has settled, it still wins over a read that started before that, and a failed read never removes it. A refusal turns the intent into what it means (an undo refused or failed: still done; handled elsewhere: gone; a limit or a failure: still open), and Now is read again. The intents belong to the session (checked against the session epoch before each send and after each answer), not to the screen. The 6-second undo rows live in `useUndoWindow` (`web/src/screens/Now/`); Undo pressed while the first request is in flight is sent when it settles, and rows laid back keep their neighbours and the server's order. When the focused control leaves the page (a row folding away, a section emptying, a refusal), `useFocusRescue` moves focus to the row's own next control, a neighbouring row, the section heading or the page heading, and never moves it otherwise. An occurrence with a complete, discard or undo waiting or on its way in this session is busy: its check and Discard are `aria-disabled` and do nothing, and the guard is the session's own record of pending writes, not the screen's, so leaving Now and coming back cannot queue a second action. An intent, and its chain of writes, is forgotten once every kept list snapshot (Now's and Upcoming's) comes from a read that started after its last write; this is checked when a read lands, when a snapshot is dropped, and when the last write settles, so an intent whose snapshots were all dropped meanwhile is forgotten too. What Now says about its rows (the live region, an announcement still waiting, the notes) belongs to the session too: it is emptied when the session epoch changes. One test, `web/src/tasks/orderings.test.tsx`, permutes one occurrence's completion (written and answered as separate events) and its undo with a live `tasks.changed` whose read is held and lands late, across three answers to the completion (carried out, handled elsewhere, limited) and three to the undo (carried out, too late, server busy), with the reads that follow succeeding, at the level of the writes and the cache; a read that fails afterwards has tests of its own. It checks what is shown at every change of the cache, that the screen ends on what a fresh read returns, and that no intent is left behind. Five further cases go through the screen's hooks on the same live path. The editor's form is filled once, when the task, the day, the members and the rooms have all been read, and is never refilled by a refetch or a live message; while a save is waiting its fields are busy, and the answer moves the member only if they are still on that editor.

Scheduling rules exist only on the server. The editor's plain sentence and next-dates preview come from a preview endpoint, so the rules are never written twice. The endpoint is `POST /api/v1/schedule/preview` (MCP tool `preview_schedule`): it takes a schedule and returns the sentence, the note under it and up to three next dates. It needs a signed-in member, and "today" is today in the household's time zone. Without a task, the dates are those of a task created today. With the optional `taskId` parameter, which the editor sends for an existing task, they are what saving that schedule on that task would give (the engine's `PreviewEdit`, with the stored task and its open occurrence), so a schedule left unchanged is never refused for a date that has passed; an unknown task is answered 404 `task_not_found`. The preview accepts every kind of schedule. An optional `missPolicy` parameter says which policy the edit would save, since switching an existing task to auto-discard can change its first date; left out, it is the stored policy when a task is named. The task editor and the development component sheet show it. In the editor, a refusal of the schedule (422 `invalid_schedule`) names no field: the form places the note at the end date when the end date is before the first due date or before today, and at the first due date otherwise; for a calendar rule, at the end date when the end-date switch is on and at the pattern otherwise. In the plain-words box, a refusal by the preview shows the server's own message in place of the sentence and the dates.

The app is a single-page app served as static files. React renders the public screens and the signed-in household screens in the browser.
