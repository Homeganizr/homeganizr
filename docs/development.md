---
title: Local development
tags:
  - architecture
---

# Local development

Status: Local tooling, isolated worktrees and the development tasks are in place.

Part of [[architecture]]. See [[workflow]] for the pull request process and [[deployment]] for operator setup.

## Local tooling

Nothing is installed globally on a developer's machine.

- **mise** pins and provides every language runtime and command-line tool (compiler, code generators, secret scanner), from a `mise.toml` at the repository root. It also holds the project's task commands.
- **Docker** runs every service the app depends on (the database first) through a compose file.

Follow the getting-started instructions in `README.md`. In a linked worktree, copy `.env.example` only if `.env` is absent, before running setup. Setup creates the managed block and prints the URLs to open.

- Migrations are embedded in the binary and applied with `homeganizr migrate up`. Two more commands exist for checks: `homeganizr migrate down-all` reverts every migration, however many there are, and `homeganizr migrate check-empty` fails unless the version is zero and nothing the migrations made is left (tables, sequences, views, types, functions, extra schemas). Roles and grants are outside that check. The goose command-line tool is kept only for creating new migration files. The migrations are SQL files in `backend/db/migrations`; one that a release contains is never changed, and a schema change is a new file ([[architecture#Stack]]). `migrate` refuses a development database made before that file, with a message that says so: delete the database, or its Docker volume, start it again with `mise run db:up` and run `mise run migrate`.
- The secret scan covers the working tree and the history reachable from `HEAD`, not every git ref, because local tooling keeps private refs that are never pushed.
- `mise.lock` pins tool versions and records checksums for downloaded tool artifacts where supported. CI actions are pinned to commit hashes.
- `mise run govulncheck` scans the backend Go module against the official Go vulnerability database and fails when the code reaches a known vulnerable symbol.
- Fonts are files in `app/assets/fonts/`, bundled with the app; nothing is loaded from another host at run time.
- Prettier is pinned in `e2e/package.json` and installed by `mise run setup:e2e`. `mise run fmt` formats `e2e/` with Prettier and `app/` with `dart format`. See [[frontend#Formatting]].
- **Worktrees are independent.** Ports, the Compose project name and the URLs built from them come from variables: defaults in `mise.toml`, overrides in `.env`. In a linked git worktree, `worktree:env` (run by `mise run setup`) derives the project name from the folder plus a hash of the full path (`homeganizr-<folder>-<hash>`) and eight ports from blocks of ten, selected by hashing the path, skipping blocks that are busy or reserved in another worktree's `.env`, and keeps them across runs. The managed block sets the loopback metrics address from the assigned metrics port, so it takes precedence over an inherited address. The block records its path and owns its variables: a copied or damaged block is regenerated, and earlier assignments of those variables in `.env` are commented out. Tasks that run the worktree's own Compose services or use its ports refuse to run before `worktree:guard` confirms the block. The shared `obs:up` task exits in a linked worktree. The tool is `backend/tools/worktreeenv`. `mise run dev` runs the backend and the Flutter app together and serves the app and the API on one address, `http://localhost:$APP_PORT` (5180 in the main checkout). The browser tests take a free port on each run. A worktree made before the Flutter app replaced the React one must run `mise run setup` once; its ports can change. The main checkout keeps the default ports. `mise run worktree:clean` removes a worktree's containers, network and volumes; `db:down` removes the current Compose project's containers and network and keeps its volumes.
- Tests that need PostgreSQL or Valkey skip when it is not reachable; run `mise run db:up` first, which starts both. The servers of the browser tests count their limits in memory. They also skip when a test needs the application role and cannot connect as it. Any other failure to create a test database fails the test. CI starts a PostgreSQL and a Valkey service, and there (`CI=true`) no test skips for want of either: a test that cannot reach it fails. `mise run test` lists skipped tests and their reasons; a plain `go test ./...` shows them only with `-v`. Each test creates its own database, owned and migrated by the migration role; see [[#Database roles]].
- The tests of `backend/cmd/homeganizr` run in parallel, to keep the `go-test` job short. The package runs at most 8 tests at once, because each test uses database connections and the server's limit is 100. A new test there calls `t.Parallel` unless it cannot, and then one comment says why. To inject a storage fault, set it on the app stack of that test, not on a package variable. A query on a view that covers the whole server, such as `pg_locks`, filters by the test's own database.
- `mise run test` runs the Go tests through gotestsum (`gotestsum --format pkgname -- ./...`), with the same `go test` flags and database settings as a plain `go test ./...`. To run a subset, call it directly from `backend/`, with `go test` arguments after the `--`: `gotestsum -- ./internal/schedule/... -run TestName`.
- CI runs the same task. There, gotestsum also writes a JUnit report and a JSON log (through `GOTESTSUM_JUNITFILE` and `GOTESTSUM_JSONFILE`, outside the checkout); the job summary shows the totals, any failed tests and the slowest tests, and the JUnit file is kept for 7 days as the `go-test-report` artifact.
- CI runs the cheap checks first and restores Go's caches from `main`; see [[workflow#Repository settings]]. It sets `GOFLAGS=-count=1` so that every test runs; a local run keeps Go's test cache.
- `mise run lint`, `mise run test` and `mise run setup` each run their parts in order and stop at the first failure. The parts can be run alone, and the CI jobs do so: `lint:go`, `lint:e2e`, `lint:migrations` and `lint:contract` (both need the release tags and a clone that is not shallow), `app:lint`; `test:go`, `app:test`, `test:scripts`; `setup:e2e` and `app:setup`.
- The `lint:e2e` task checks Prettier formatting and types of the browser tests; `app:lint` checks the format of the Dart code and analyses it. `mise run build` first runs `mise run build:web`, which builds the Flutter app for release (`app:build`, that is `app/tool/release.sh`) and copies `app/build/web` into `backend/internal/webui/dist`, then builds the binary with the web app inside. `app:build` alone leaves that copy as it is. The folder is ignored by git apart from its placeholder. Once it is filled, every later `go run` and `go test` embeds those files until the next `build:web`; in development the app is not served from there but run by `mise run dev`, with hot reload. `mise run app:member` creates a household and its member on the running development backend and prints the password.
- A new Flutter version is three changes: the pin in `mise.toml`, and both `FLUTTER_VERSION` and `FLUTTER_COMMIT` in `backend/Dockerfile`. The image build stops if the two Dockerfile values do not belong together. The phone builds (`mise run app:ios`, `app:ios:release`, `app:android`, `app:android:release`) need Xcode or the Android SDK, which `mise` cannot provide; `app/README.md` says what to install and how to sign a build for your own phone. CI builds for Android only, so run `mise run app:ios` after a change in `app/ios/` or of a native package.
- `mise run app:ios:testflight` builds the iOS app for release and sends it to TestFlight. `app:ios:testflight:build` and `app:ios:testflight:upload` do one half each. Ruby and fastlane are pinned in `app/ios/mise.toml`. The Apple account values come from the environment; keep them in the untracked `mise.local.toml`, never in the repository. `app/README.md` ("TestFlight") lists them.
- Without a terminal, stop `mise run dev` with a signal to its process group, so that the backend and the app both end.
- Go's module cache and npm's cache stay in their default locations in the home directory. They are caches, not installed tools.

## Browser tests

Run `mise run e2e:install` to install the Playwright browser under `e2e/node_modules`, then `mise run e2e` to run the specs in `e2e/tests/`. Run `e2e:install` again after each `mise run setup`, which empties that folder. They run in Chromium only (owner's decision, 2026-12-23). A run first builds the app for release and the backend into the ignored `bin/homeganizr-e2e`, every time, so neither is older than the source; `E2E_SKIP_APP_BUILD=1` keeps the last app build. Each test then starts its own server, with the app inside, on a free port and on its own database: the tests share nothing, and each drives what a household would get. Start the specs through the task. Arguments after `--` go to `playwright test`. The setup in `e2e/scripts/` creates one scratch PostgreSQL database owned by the migration role and migrates it as that role. Each test's server gets a copy of it and a picture folder of its own, and the test does the [[tenancy#First run|first-run setup]] with a setup code fixed for the tests. The backend runs with the restricted application role. See [[#Database roles]]. The test run drops its scratch databases afterward.

The page is a canvas, so a test finds a control by its name for tests (`flt-semantics-identifier`; "Names for tests" in `app/README.md`) and acts through the helpers in `e2e/support/app.ts`. Every test also fails on a violation of the page's Content-Security-Policy, on an uncaught error and on a request to another host.

With `CI` set, a failed spec is retried once, its trace is recorded on the retry, and an HTML report is written to the ignored `e2e/playwright-report/` and a JSON one to `e2e/test-results/`. Without it there are no retries and only the list output.

The tests arrange their data through the API (`e2e/support/api.ts`) and read mail from the catcher (`e2e/support/mail.ts`). Each test has its own server, so its limits are its own. The new-version spec (`version.spec.ts`) changes the version inside the app as the browser receives it, so the app looks older than its server.

## Database roles

The development database server has three roles, the same three the tests and CI use. [[tenancy#Database roles]] says what each may do.

| Role | Variables | Default name | Used for |
|---|---|---|---|
| Bootstrap superuser | `POSTGRES_USER`, `POSTGRES_PASSWORD` | `homeganizr` | Creating the other two roles and the databases. Creating and dropping the test databases. Never for migrations or the app. |
| Migration role | `POSTGRES_OWNER_USER`, `POSTGRES_OWNER_PASSWORD` | `homeganizr_owner` | Owns the database. `mise run migrate` and the tests' migrations run as it. |
| Application role | `POSTGRES_APP_USER`, `POSTGRES_APP_PASSWORD` | `homeganizr_app` | `mise run dev`, the browser tests' backend, and tests acting as the app. |

`mise.toml` builds three connection settings from them: `HOMEGANIZR_DATABASE_URL` (application role), `HOMEGANIZR_MIGRATE_DATABASE_URL` (migration role; the Go tests read the same setting, so they migrate as a deployment would) and `HOMEGANIZR_TEST_SUPERUSER_URL` (bootstrap, tests only). In a Go test, `testdb.New` returns a database owned by the migration role and `testdb.SuperuserURL` is the only way to the superuser.

The init script `ops/postgres/init/10-roles.sql` creates the migration and application roles and gives the database to the migration role. The PostgreSQL image runs it once, when the database volume is new. `mise run db:up` only starts the services.

## The first run in development

A migrated database has no household, and the app opens the setup screen ([[tenancy#First run]]). `mise.toml` sets the setup code to `homeganizr-dev-only` (`HOMEGANIZR_SETUP_CODE`), so the server does not make a new one at each start. Two ways to do the setup:

- Open the app and fill in the setup screen with that code.
- Run `mise run app:member`. It sets the household up with the member Sam, `sam@example.test` (or the address given as argument) and the password `homeganizr-dev-only`. It works once per database.

## Local observability

`mise run dev` writes the backend's JSON log to the terminal at Debug by default. Set `HOMEGANIZR_LOG_LEVEL=info` for the usual deployment level.

The shared Grafana, Prometheus, Loki and Alloy stack runs from the main checkout. To read backend logs in Grafana, stop the host backend first so the container can bind port 8080. From the main checkout run:

```sh
mise run obs:up
docker compose --profile app up -d --build backend
```

Open <http://localhost:3000>, sign in with the development account (`admin` / `admin`), then select **Explore** and the Loki data source. The collector reads container logs from the main checkout. The backend container also defaults to Debug. See [[observability#Logging]] for log fields and levels.

## Development workflow

1. Change `api/openapi.yaml` first.
2. Run `mise run generate` to regenerate server code, MCP tools and client code.
3. Wire the generated code in handlers and in the frontend. Generated files are never edited.
4. CI regenerates and fails if the result differs from what is committed.

WebSocket event payloads are defined as schemas in the same OpenAPI document, so their types are generated on both sides as well.

### Keeping apps and servers compatible

A phone gets its app from TestFlight or a store, and a server is upgraded by the person who runs it, so the two are often at different versions (owner's decision, 2027-01-02: follow the usual practice of the industry). Four things keep them working together. The hard stop of [[#Raising the oldest app version]] is the last resort.

```mermaid
flowchart TD
    C[A change to api/openapi.yaml] --> Q{Does it only add what an installed app survives?}
    Q -- yes --> L[mise run lint:contract passes]
    Q -- no --> E{Can the new form be added beside the old one?}
    E -- yes --> L
    E -- no --> O[The owner decides: a line in api/accepted-breaks.md, and perhaps a higher minimum app version]
    L --> R[Removing the old form later: the owner decides, as for any break]
    L --> A{Does a part of the app need the new server?}
    A -- yes --> F[Name it in ServerFeature with the next release]
    A -- no --> D[Done]
    F --> D
```

- **The contract only adds.** The rule is in `AGENTS.md`. What an installed app survives: a new operation, a new optional field on an open response shape, a new value of an enum in a response, and a new member of a union that already has a discriminator (the generated client keeps unknown values: `unknown_enum_values: preserve` and `unknown_discriminator_values: preserve` in `app/swagger_parser.yaml`). What it does not survive: a new success status (this is what forced `0.0.10`), and, for apps up to `0.0.10`, any new field on a shape the contract closes with `additionalProperties: false`, which includes every live message and the schedule inside a task. A new required response field is refused for the other direction: a newer app would require it from an older server that does not send it.
- **The app reads tolerantly from the first release after `0.0.10`.** A step of `mise run app:generate` (`app/tool/tolerant_client.dart`) turns `disallowUnrecognizedKeys` off in the generated client, so an unknown field is dropped without an error. The contract is not opened and the server validates as before. One trap stays: the app sends some shapes back whole, the schedule of a task for one, so a field added there later is lost when this app saves. Such a field must mean "keep" when it is absent.
- **The check.** `mise run lint:contract` (`.github/scripts/released-contract.sh`, part of `mise run lint` and of the `scripts` job) compares `api/openapi.yaml` with the contract of the newest release tag that is an ancestor of the commit, using `oasdiff` with the levels in `api/contract-levels.txt`. Like `lint:migrations` it needs the release tags and a clone that is not shallow. `GET /live-message` in its output stands for the live messages, which no path refers to. It cannot see a change of meaning, or an error code that exists only in a description: the backend reviewer looks for those.
- **An accepted break** is one line in `api/accepted-breaks.md` under `## Since vX.Y.Z`, with `Reason:` and `Decided by:`. Only the owner adds one. It stops counting at the next release.
- **A soft note before the hard stop.** The health answer states `recommended_app_version`, a constant `Recommended` in `backend/internal/appversion/` with no setting. A phone or a tablet with an older app shows a note that can be put away ([[product#Live updates]]). A test keeps minimum ≤ recommended ≤ the version in `app/pubspec.yaml`. Raise `Recommended` at a release only once members can install that app version.
- **A newer app on an older server.** The app reads the server's version from the health answer and keeps one list, `ServerFeature` (`app/lib/core/server/server_feature.dart`), of what needs which server ([[frontend#A server older than the app]]). There is no list of capabilities in the contract: every released server already states its version, and features arrive in release order. The app also states the oldest server it works with, a constant beside that list: below it, one screen says that the server is too old ([[product#Live updates]]).

### Raising the oldest app version

The server refuses an app older than the constant in `backend/internal/appversion/` ([[architecture#HTTP server rules]]). Raising it is rare and is the owner's decision, recorded as a row of the table `minimums` above the constant, with its reason; a test fails when the current value has no row. It is raised, in the same pull request, only when a change must break apps already installed and cannot be made additive ([[#Keeping apps and servers compatible]]): an answer they cannot read, a request they send that is now refused, or an operation that is removed (an old app gets 404 there, not 426, unless the minimum was raised). The new minimum is the version of the release that carries the change. The version in `app/pubspec.yaml` and the next release tag must not be lower than the minimum; the release workflow checks the tag.

## Agent skills

Skills are instructions that agents load. One copy of each skill exists, in `.agents/skills/<name>/`, a folder that Codex and other providers read directly. Claude Code reads `.claude/skills/<name>`, which is a relative symlink to `../../.agents/skills/<name>`. Both the folders and the symlinks are committed. Three kinds of skill live there:

| Skill | Where it comes from |
|---|---|
| `orchestrator` | Written here and owned by the orchestrator ([[workflow#Agents]]). |
| One skill per role: `backend-dev`, `backend-reviewer`, `database-reviewer`, `design-reviewer`, `docs-checker`, `frontend-dev`, `frontend-reviewer`, `integrator`, `qa`, `review-summarizer`, `security-reviewer`, `translator` | Written here and owned by the orchestrator. Each holds the instructions of the role with the same name ([[workflow#Agents]]). The Claude file `.claude/agents/<role>.md` is thin: it names the role, the model (checked against the table in [[workflow#Models]]) and the tools, preloads the skill, and tells the agent to read `.agents/skills/<role>/SKILL.md` if the skill is not already in its context. A Codex brief names that file. |
| `simple-english` | A third-party skill from the public repository `AminBlg/SimpleEnglish` (MIT licence). The orchestrator applies its document rules to plans and briefs before it hands them to other agents (owner's decision, 2026-12-13). |

**Our own skills are written in place; third-party skills are installed and pinned.**

- **Our own skill.** Write `.agents/skills/<name>/SKILL.md` directly, and commit the symlink next to the others: `ln -s ../../.agents/skills/<name> .claude/skills/<name>`. The link is relative and points inside the repository, never at an absolute path or outside it. Do not install our own skills with the `skills` command.
- **A role skill's `description`** starts with "For an agent launched as the `<role>` role", so that a session that is not that role does not pick the skill up and start doing the role's work.
- **A third-party skill** is installed with the `skills` command and pinned in `skills-lock.json` at the repository root. The lock records the source repository, the exact commit and a hash of the installed files. The files themselves are committed too, so a clone needs no install step. The command puts the real files in `.agents/skills/<name>/` and the symlink in `.claude/skills/<name>`. The upstream licence text is kept beside the skill's folder, as `.agents/skills/simple-english.LICENSE`, outside the folder so that the lock's hash of the installed files still matches.
- **Windows** needs symlink support in git (`core.symlinks=true`, which on Windows needs Developer Mode or an elevated shell). Without it, git writes each link as a small text file, and Claude Code does not see the skills.

- **Restore from the lock:** `DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 mise exec -- npx --yes skills install`. It fetches the commit that the lock records, never a newer one, and restores the same layout.
- **Add one:** `DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 mise exec -- npx --yes skills add <owner>/<repo>@<full commit> --skill <name> --agent claude-code --agent codex -y`. Project scope is the default; never use the global flag.
- **Telemetry:** the command collects usage data unless both variables above are set. Set them on every call.

A skill is text that agents obey, so a third-party skill is untrusted until someone has read it. Before a new skill or an update is committed, the orchestrator reads every file of it at the pinned commit, as it would screen an outside pull request ([[workflow#Outside contributions]]), and only the skill itself is installed: no plugin, no hook, no output style. An update is a new commit in the lock and a diff to read. Do not run `skills update` without that review.

An outside pull request may not change `.agents/` or `.claude/`: both steer agents, so the rules check names them as protected paths ([[workflow#Outside contributions]]).

## Secrets

- Keep real secrets in local configuration or in the deployment's secret store. The tracked `.env.example` holds placeholders. See [[architecture#Go conventions]] for flags, environment variables and config files.
- Gitleaks scans staged changes in the pre-commit hook. `mise run secrets` scans the working tree and history reachable from `HEAD`, and CI runs that task.
- `mise run setup` enables the pre-commit hook. GitHub push protection runs on push. The CI scan checks what reached the repository.
- Development defaults (`homeganizr`, `homeganizr_owner` and `homeganizr_app` for PostgreSQL, `admin`/`admin` for Grafana) are accepted by the owner for local tools. CI uses passwords of the same kind for its throwaway database. Compose publishes development ports on loopback. The host-run backend defaults to `:8080`. Use separate credentials for [[deployment]].

## Pictures in development

Pictures are kept on disk by default, under `.data/pictures` in the checkout (`mise` sets `HOMEGANIZR_PICTURES_DIR`; the binary's own default is `data/pictures`). The development compose file also has an `s3` service, a local S3-compatible store, so that the object-store code is tested without any cloud account; the same test suite runs against both kinds of storage.
