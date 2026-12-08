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

## Development workflow

1. Change `api/openapi.yaml` first.
2. Regenerate server code, MCP tools and client code.
3. Wire the generated code in handlers and in the frontend. Generated files are never edited.
4. CI regenerates and fails if the result differs from what is committed.

WebSocket event payloads are defined as schemas in the same OpenAPI document, so their types are generated on both sides as well.

## Secrets

- Configuration comes from environment variables. The repository holds only an example file with placeholder values.
- A deterministic secret scanner (gitleaks) runs as a pre-commit hook and again in CI on every push and pull request.
- The hook is active only after `mise run setup`, and `git commit --no-verify` skips it. The CI scan runs after the push. The check that blocks a secret before it reaches GitHub is GitHub's own push protection, which is enabled on the repository.
- Development defaults (`homeganizr` for PostgreSQL, `admin`/`admin` for Grafana) are accepted by the owner for local tools. Every port is bound to localhost, and [[deployment]] forbids reusing them.
- Migrations take an advisory lock, so running them from several places at once is safe, and give up after 5 seconds if a table they need is locked, rather than stalling the app.
