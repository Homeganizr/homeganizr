# Homeganizr — architecture

Status: The Go API and the Flutter app serve the [[product#Screens in v1|implemented screens]]. Sign-in, live updates, the scheduling engine and operator observability are in use. A member's agent uses the household through [[mcp#Member access|MCP]], with a connection the member approved or a personal access token.

This note describes the backend's layers, conventions and dependencies. The linked notes cover the parts that have their own rules.

## Architecture topics

| Note | What it covers |
|---|---|
| [[tenancy\|Household data and access]] | The one household, the first run, database roles, sessions, sign-in limits, places, items and membership. |
| [[scheduling\|Scheduling and storage]] | Task and occurrence transactions, dates and roll-forward. |
| [[frontend\|Frontend architecture]] | Theming, query state, forms and the task screens. |
| [[live-updates\|Live updates over WebSocket]] | The event contract, delivery, connection lifetime and reconnects. |
| [[mcp\|Model Context Protocol]] | Tool generation, transport and the shared request pipeline. |
| [[observability\|Observability]] | Operator metrics and the logging standard. |
| [[translations\|Translations]] | Language, format preferences and catalogue checks. |
| [[development\|Local development]] | Tooling, tests, worktrees and secrets. |

## Requirements

| # | Requirement | Source |
|---|---|---|
| R1 | The project is open source. Nothing secret may ever be committed. | Owner |
| R2 | One server holds one household. Each household runs its own server (owner's decision, 2026-12-24). | Owner |
| R3 | The backend must be fast under load. | Owner |
| R4 | The API is contract-first: the OpenAPI document is updated first, code is generated from it, and generated code is never edited by hand. | Owner |
| R5 | Every change that another screen needs to know about is pushed over WebSocket, to one member or to the whole household. | Owner |
| R6 | Mainstream, proven languages and frameworks only. | Owner |
| R7 | Clear layering with standard patterns: repositories, and a cache layer around database reads that may start as a pass-through. | Owner |
| R8 | Colours are driven by semantic colour roles (`app/lib/design/tokens.dart`) so that colour variants can be offered later by swapping the values behind them. | Owner |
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
| Request pipeline (`backend/internal/api/`) | Hand-written, one instance for HTTP and MCP: the body limit, operation and origin checks, member resolution, contract validation, parameter decoding and the handler. It also supplies standard error responses. A JSON body is read once, by a strict decoder (`strictjson.go`), and the handler receives exactly the value that was validated. |
| Handlers | Implement the generated server interface. Translate between transport types and domain types. No business rules. |
| Services | Business rules. They call the scheduling engine, a separate package of pure functions with no I/O and no clock (`internal/schedule`): dates are whole days in its own `Date` type, and "today" is always a parameter, so it can be tested exhaustively. |
| Repositories (interfaces) | What the services need from storage, expressed per aggregate (tasks, occurrences, members, places, items, households, agent tokens). |
| Cache | Wraps each repository behind the same interface. A pass-through at first. Optional, by configuration. |
| Query metrics | Wraps each repository behind the same interface and records the duration and outcome of every call. Optional, by configuration. |
| Query log | Wraps each repository behind the same interface and logs every call at Debug, and a slow call at Warn. Always present; the log level decides what is written. |
| Storage | The database implementation of the repositories. |
| Events | A publisher interface the services call after a change. Delivers to WebSocket connections. |

HTTP and MCP enter the same pipeline. The public MCP health tool reaches its handler. A request to `/mcp` without a token is refused before MCP with 401 `not_signed_in`, the call of the health tool excepted ([[mcp#Member access]]); on a `public` demo it reaches the pipeline, where a household tool call without a member stops with `not_signed_in`.

```mermaid
flowchart TD
    Browser[Browser] --> HTTP[Transport, generated from the contract]
    Agent[AI agent] --> MCP[MCP tools, generated from the contract]
    HTTP --> Pipeline[Request pipeline]
    MCP -->|Public health, and member tools with a token| Pipeline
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

Each repository interface in `backend/internal/store/` defines the methods its four implementations must provide. The generator at `backend/tools/repogen` reads the interfaces during `mise run generate`.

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

- The chain is storage, then query log, then query metrics, then cache, then the services. The query log and metrics measure calls into storage, including work inside each repository method. Cache hits bypass both wrappers.
- The query log is always in the chain. With Debug off, it still measures the call to decide whether to log a slow-query warning.
- A layer that is switched off is simply not placed in the chain. No no-op type is needed: the services hold the interface and cannot tell the difference.
- Cache hit and miss counts belong to the cache layer when real caching is added.

## Go conventions

- **Context everywhere.** One root context is created in `main`, cancelled on interrupt or termination, and passed down to every component. Every function that does I/O or can block takes `ctx` as its first parameter, from the handler through service, cache, metrics and repository to the database call. Goroutines are started with a context and stop when it is cancelled.
- `context.Background()` and `context.TODO()` appear only in `main` and in tests. A context is never stored in a struct.
- The request id, the signed-in member and logger attributes travel in the context.
- The linter enforces these rules (contextcheck, noctx, containedctx, fatcontext), and the logging rules: sloglint requires the context-aware `slog` calls, constant messages and constant snake_case keys, global `slog` calls are banned, and so are printing (`fmt.Print*`, `print`, `println`, writing to standard output or error directly), the standard `log` package and building a logger anywhere but in the logging package and its test helper, in `backend/internal/` and `backend/cmd/`. Command writers and raw file handles are banned the same way. The marked exceptions are the bridge that sends net/http's own error log through `slog`, the table printed by `migrate status` and the output of `version`; every `//nolint` must name its linter and give a reason. Generators under `backend/tools/` are command-line tools and may print.
- Configuration is read once, by Viper, from flags, then environment variables prefixed `HOMEGANIZR_`, then an optional file, into one typed struct validated at startup. Application code reads configuration from that struct.

## HTTP server rules

- The public HTTP router sets `Cache-Control: no-store` on responses for `/api` and paths under `/api/`, including refusals and errors.
- The same server serves the web app, built into the binary (`backend/internal/webui/`), on the same address as the API. It never answers inside `/api` or `/mcp`: an unknown path there gets the API's own not-found answer. A `GET` for any other path that is no file answers the page, so that a reload on a client route works. A missing file answers 404 with `no-store` and never the page, so a stale script or a missing font never receives HTML: that is any path below a top folder of the build, and any path whose last part has a dot.
- Caching of the web app: Flutter's build does not put a hash in every file name, so every file, the page (`index.html`) included, is sent with `no-cache` and an `ETag` made from its content, and answers 304 when the browser's copy matches, also when a compressing proxy has turned the tag into its weak form. Only `fallback_fonts/**`, whose names carry a version and a hash, is sent with `public, max-age=31536000, immutable`. There is no service worker, so none can keep an old build alive after an upgrade. Web responses carry `X-Content-Type-Options: nosniff`; the page also carries `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer` and a Content-Security-Policy. The policy is `pagePolicy` in `backend/internal/webui/webui.go`, with the reason for each line beside it: everything comes from the app's own origin, scripts may run WebAssembly (the app and its drawing engine are compiled to it), images and frames may be `blob:` (pictures being chosen, and the label, which is printed from a hidden frame), and nothing may frame the page. A loosening of it is explained in that file. The first visit transfers about 3.9 MB compressed and a second visit about 5 KB (measured on the production stack, 2026-12-24).
- The OAuth paths for assistants, `/oauth/*` and `/.well-known/oauth-*`, are outside the contract too, served by `backend/internal/oauthweb/` ([[mcp#Connecting with OAuth]]).
- `/mcp-setup.md` is a public page outside the contract, served by the backend and not by the web app ([[mcp#The page of connection instructions]]).
- A demo server ([[product#Demo servers]]) is the same binary with `HOMEGANIZR_DEMO_MODE` set. The contract marks each operation that a `public` demo refuses with `x-public-demo: refused`; the shared pipeline answers 403 `not_in_public_demo` for them, over HTTP and over MCP alike. The demo service (`backend/internal/service/demo.go`, with its seed beside it) fills the household and runs the reset job. A `public` demo counts its limits per client address as well ([[tenancy#Demo servers]]).
- The app on a phone or a tablet is a second client of the same API, at the address the member types. It uses the routes and the session cookie of the web app and sends neither `Origin` nor `Sec-Fetch-Site`; the contract has no route of its own for it ([[tenancy#Sessions on a phone or a tablet]]).
- **The oldest app the server works with** is a constant in `backend/internal/appversion/` (owner's decision, 2026-12-25: built into the server, with no setting). The app sends its version in the header `Homeganizr-App-Version`, and as `app_version` on the live connection. The check is the first step of the request pipeline: a version lower than the minimum gets 426 `app_too_old` with the minimum, before the body or the session is read. A request with no version, or with one that is not a version, is never refused, so that agents, `curl` and monitoring keep working; health, metrics and `/mcp` are never checked. `GET /api/v1/health` states the minimum as `minimum_app_version`, and the version it recommends as `recommended_app_version` (a second constant, `Recommended`, also without a setting; a test keeps minimum ≤ recommended ≤ the app's own version). Each value the minimum ever had has a recorded reason in the package. The opposite direction, an app newer than its server, is handled in the app from the health answer's `version`, with no list of capabilities ([[development#Keeping apps and servers compatible]]). The 426 leaves out the `Upgrade` header that RFC 9110 asks for, on purpose, for browsers behind an HTTP/2 proxy; that case was not tried in Safari.
- A binary built without the web files serves the API only. At start it logs `serving the web app built into the binary` or `no web app is built in: serving the API only`.
- Every request gets a server-generated request id. The server ignores incoming `X-Request-Id` headers.
- The server sets read, write and idle timeouts, a header size limit (64 KiB), a body size limit (1 MiB) and a per-request deadline (15 s). All are configuration (`http.*`).
- In-flight requests are allowed to finish on shutdown, up to the shutdown timeout.
- The recovery middleware logs the panic's Go type and the stack, never the recovered value, and increments the panic counter. It writes the standard error response if headers are still uncommitted. It lets `http.ErrAbortHandler` propagate. The background jobs, the live hub and the mail worker recover a panic too and log it by the same rule ([[observability#Logging]]).
- When authentication or a handler observes client cancellation, the error path can record 499 in the request log with the cancellation detail at Debug.
- Error responses contain a stable `code` and a translated `message`. A validation message identifies the field and the rule when it can. Malformed requests can get a general message. Diagnostic detail follows the [[observability#Logging|logging standard]].
- Decoding and OpenAPI validation generally fail with 400. Validation of a time-of-day field's pattern or length returns 422 `invalid_time_of_day`. A schedule that fails a domain rule returns 422 `invalid_schedule`. Domain refusals also use other statuses, such as 409 for a conflict. Messages can include a value the server parsed and formatted, such as a date.
- JSON body fields declared as integers accept whole numbers written with a zero fraction, such as `1.0`. Path and query integers go through the generated parameter binders.
- Request bodies use JSON. An explicit non-JSON content type is refused with 415. A missing content type goes through contract validation. Generation fails if the contract declares a non-JSON request body.
- JSON keys must match the contract exactly, including case. The strict decoder refuses, with 400: a key that matches a contract property only loosely (case, Unicode folding, `-` and `_`), duplicate keys, anything after the first value, invalid UTF-8, numbers out of range, and nesting deeper than 64.
- The database pool sets a statement timeout and an idle-in-transaction timeout (`database.*`), and the server refuses to start if the database is unreachable: the startup check retries an unreachable database, with a growing pause, and gives up after 10 seconds. A database that says it is starting up or shutting down is retried too. Any other error answer, such as a wrong password, is not retried.
- At the request deadline the middleware cancels the request context. When the handler returns, the middleware logs a timeout at Warn and writes 504 `timeout` if the response is still uncommitted.
- A shutdown that has to cut requests off at the shutdown timeout logs a Warn and still exits cleanly.
- Storage code keeps PostgreSQL `date` values as `pgtype.Date`; repositories convert them to the engine's `schedule.Date`.

## Stack

| Concern | Choice |
|---|---|
| Command line and configuration | Cobra and Viper. Subcommands `serve`, `migrate`, `version`, and `two-step-off` ([[tenancy#Two-step sign-in]]). |
| HTTP server | Go standard library `net/http` with the chi router |
| Server code generation | oapi-codegen, strict-server mode, from `api/openapi.yaml` |
| Request validation | kin-openapi's `openapi3filter`, called from the request pipeline against the operation the router matched, with the project's strict JSON decoder. Same document as the generated code. |
| MCP | `github.com/modelcontextprotocol/go-sdk`; tools generated from `api/openapi.yaml` |
| Database access | pgx v5 with its connection pool; sqlc generates typed Go from SQL queries |
| Migrations | goose. Plain SQL files. A file that a release contains is frozen: it is never edited, renamed or removed, because databases migrated by that release exist, and a change to it would never reach them. A schema change is a new file. `mise run lint:migrations`, part of `mise run lint` and of CI's `scripts` job, compares each migration with the first release that has it and fails on a difference. A test upgrades the schema of each earlier release and compares the result with a new database. |
| WebSocket | `github.com/coder/websocket` |
| Logging | `log/slog` from the standard library, JSON output |
| Translations | go-i18n on the server. In the app, catalogues in i18next's JSON format, turned into ARB files and Dart by `app/tool/l10n.dart` and `flutter gen-l10n` ([[translations]]) |
| Identifiers | UUID version 7 for stored domain IDs. Request IDs use `uuid.NewString()`. |
| Passwords and sessions | Passwords use Argon2id from `golang.org/x/crypto`. PostgreSQL holds hashes of opaque session tokens. |
| Scheduling engine | Written in the project on the standard `time` package. No recurrence library: the rule set is small and "repeats after completion" is not something those libraries model. |
| Process lifecycle | `golang.org/x/sync/errgroup` |
| Valkey client | `github.com/valkey-io/valkey-go` |
| Go tests | Standard `testing` with `github.com/stretchr/testify`. Database tests create scratch databases on the configured PostgreSQL server. |
| Go test runner | gotestsum, a wrapper around `go test`, pinned in `mise.toml`. It prints one line per package and groups failures at the end, and writes the JUnit report CI publishes. |
| Go lint | golangci-lint |
| Frontend routing | go_router, with addresses as paths |
| Frontend styling | Flutter widgets and tokens of our own in `app/lib/design/`, on Material's base. No component library beyond it. |
| Frontend tests | `flutter test` for widgets and logic; Playwright in Chromium for browser tests, in `e2e/`, run in CI on `main` and on a pull request when asked with the `run-e2e` label |
| Fonts | Self-hosted through `@fontsource` (Bungee, Silkscreen, Atkinson Hyperlegible); nothing is loaded from a third party at runtime |
| Frontend build | Flutter and Dart, pinned in `mise.toml`; the release build is `app/tool/release.sh`. The app targets the web, iOS and Android from one codebase; see `app/README.md`. |
| Client code generation | `swagger_parser` makes a dio client with freezed types from `api/openapi.yaml`; `build_runner` makes the providers and JSON code |
| Reading server data in the app | The generated Dart types. WebSocket messages go through `readLiveMessage`, which ignores a broken frame and a type this build does not know. |
| Server data in the app | Riverpod, with the `Query` mixin of `app/lib/core/query/` |
| Tools and tasks | mise (`mise.toml`) |
| Services | Docker Compose (`compose.yaml`) runs PostgreSQL, Valkey (the counts of the limits, [[tenancy#Where the counts live]]), Mailpit, Grafana, Loki, Alloy and Prometheus for development. `deploy/compose.yaml` is the production stack; see [[deployment#Running with Docker Compose]]. |
| Image and release | `backend/Dockerfile`, built from the repository root: a Flutter stage builds the web app, a Go stage builds the binary with the web app inside, and the final image is distroless and runs as a non-root user. `.github/workflows/release.yml` builds and publishes the image when a version tag is pushed; see [[deployment#Releases]]. |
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
| `backend/internal/appversion/` | The oldest app version the server works with, the version it recommends, and the comparison of versions. |
| `backend/internal/store/` | Everything about storage (owner's layout, 2026-12-05). The package itself holds the repository interfaces and domain types; services and handlers import only this. |
| `backend/internal/store/postgres/` | Repository implementations; `gen/` holds sqlc output, never edited. Imported only by the wiring and by tests. |
| `backend/internal/store/valkey/` | The counts of the limits on sign-in tries, links and mail, kept in Valkey, with the fall-back to memory. Imported only by the wiring and by tests. |
| `backend/internal/store/cache/` | Cache wrappers around repositories (pass-through). |
| `backend/internal/store/querymetrics/` | Query-metrics wrappers around repositories, generated; the shared collectors are hand-written. The metric and its label keep the word `repository`. |
| `backend/internal/store/querylog/` | Query-log wrappers around repositories, generated; the shared `QueryLog` they call is hand-written. The log field and message keep the word `repository`. |
| `backend/internal/webui/` | The built web app, embedded in the binary, and the handler that serves it. `dist/` holds a placeholder in git; `mise run build:web` fills it. |
| `backend/internal/observability/` | The logger, the request id, the shared log keys, HTTP metrics. |
| `backend/internal/logtest/` | Test helper that captures log lines so tests can assert them. |
| `backend/internal/api/` | The request pipeline shared by HTTP and MCP: validation, exact property names, error answers. |
| `backend/internal/mcp/` | MCP server and tools. `fixture/` holds the test harness and generated code. |
| `backend/internal/oauthweb/` | The OAuth paths for assistants and the approval page (HTML and CSS built in). |
| `backend/internal/oauthclient/` | What a client says about itself: the registered form of a `client_id`, and the reading of a metadata document. |
| `backend/internal/toolcatalog/` | The generated list of member tools with their group and whether they change something, for the [[mcp#Member access|tool policy]] and the House screen. |
| `backend/tools/repogen/` | The repository-layer generator. |
| `backend/tools/mcpgen/` | The MCP tool generator. |
| `backend/tools/errgen/` | Lists the project's own error texts, for the allowlist that decides what an error may show in the log. |
| `deploy/` | The production Compose file, its `.env.example`, the database role bootstrap and the backup and restore scripts. |
| `backend/internal/config/` | The typed configuration struct, loaded by Viper. |
| `backend/internal/auth/` | The authenticator: from a carried proof to a member of a household. |
| `backend/internal/clientaddr/` | The client's network address, with trusted proxies. |
| `backend/internal/events/` | Event publisher and WebSocket hub. |
| `backend/db/migrations/`, `backend/db/queries/` | SQL migrations and sqlc queries. An index on a table that already holds rows is built without blocking writes: the migration is marked `-- +goose NO TRANSACTION`, drops the index concurrently if it exists (a concurrent build that failed leaves an invalid index behind, and this lets the migration run again), then creates it concurrently. The down drops it concurrently. A check on such a table is replaced the same way, without a transaction: it is swapped as `NOT VALID`, then validated under a lock that lets reads and writes go on. |
| `app/` | The Flutter app; `gen/` folders, `*.g.dart` and `*.freezed.dart` are generated, never edited. Its own guide is `app/README.md`. |
| `e2e/` | The browser tests (Playwright, Chromium). |

## Pictures

What members see is in [[places#Pictures]]; the operator's side is in [[deployment#Pictures]]; the tables are in [[tenancy#Places and items]].

```mermaid
flowchart LR
    U[Upload, raw bytes] --> C{Format, size and pixel count allowed?}
    C -- no --> N[Refused, nothing stored]
    C -- yes --> D[Decode, turn upright, drop metadata]
    D --> E[Encode two JPEG copies]
    E --> S[Storage: disk or object store]
    S --> R[Row in pictures]
```

- **Two packages.** `backend/internal/picture` checks and re-encodes a file; `backend/internal/blob` is the storage, one small interface with two implementations, a folder on disk and an S3-compatible store, chosen by `pictures.storage`.
- **A file is never stored as sent.** The format is read from the content. The limits are 10,000,000 bytes, 51 million pixels and 65,535 px a side, checked from the header before the image is decoded, so that a small file declaring a huge picture costs nothing. Three more bounds apply to the decoding itself: the memory it would need, judged from the header (288 MiB, which can refuse a picture under the pixel limit), the number of scans in a progressive JPEG (30), and the time (20 seconds). Decoding uses the Go standard library and the Go project's own image packages, with no C library, so the image stays distroless and builds for both processor families.
- **Uploads share a bounded number of places** so that memory stays bounded. A member has two uploads at a time, their agent's included; a third waits up to 5 seconds and is then told the server is busy. One picture is decoded at a time. An upload has its own time limit, `http.upload-timeout` (3 minutes), and its own body limit, declared in the contract with `x-max-body-bytes`.
- **Pictures are served by the app**, after the same checks as any household data, with a fixed image content type, `nosniff` and a private cache policy. Nothing is ever served from a public folder or a public bucket address. With an object store, nothing is written until a check has shown that the bucket is private.
- **Erasing** goes through the queue in [[tenancy#Places and items]], drained by a job about once a minute.
- **Dependencies added:** `aws-sdk-go-v2` for the S3 protocol, and the Go project's image package for WebP. Development and the tests use a local S3-compatible service in Docker ([[development]]).
