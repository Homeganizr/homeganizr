<img src="assets/icon.svg" width="64" height="64" alt="">

# homeganizr

A web app for running a house: household tasks with flexible scheduling, and no blame.

Status: early development. The design is chosen and mocked up; the application is a skeleton with a single health-check endpoint. No product feature works yet. Everything described here is in the open foundation pull request; until it is merged, `main` holds only the documentation and the commands below have nothing to run.

## Getting started

You need [mise](https://mise.jdx.dev) and Docker. Nothing else is installed on your machine.

```sh
mise install        # runtimes and tools, pinned in mise.toml
mise run setup      # git hooks and web dependencies
cp .env.example .env
mise run db:up      # PostgreSQL and Valkey
mise run migrate
mise run dev        # backend on :8080, web on :5173
```

| Task | What it does |
|---|---|
| `mise run generate` | Regenerates server code, typed queries and client types from `api/openapi.yaml` and the SQL files. |
| `mise run test` | Runs the backend tests through gotestsum (one line per package, failures grouped at the end), then the web tests. |
| `mise run lint` / `build` | Linters and builds for backend and web. |
| `mise run check-generated` | Fails if generated code is out of step with its sources. |
| `mise run secrets` | Scans the repository for secrets. The same scan runs before every commit once `mise run setup` has enabled the hook. |
| `mise run e2e:install`, `mise run e2e` | Installs the test browser inside the project, then runs the browser tests against a real database and backend (needs Docker). |
| `mise run obs:up` | Starts Prometheus, Loki, Alloy and Grafana. |
| `mise run db:down` | Stops every service; data volumes are kept. |

### Working in several worktrees

Each linked git worktree gets its own PostgreSQL, Valkey and ports, so several can run at once. `mise run setup` runs `worktree:env`, which writes a block to `.env` with a Compose project named `homeganizr-<folder>-<path hash>` and a set of ports above 20000, and prints the URLs. The main checkout keeps 5432, 6379, 8080, 9090 and 5173.

- In a worktree, every task that uses Docker or the ports refuses to run until `mise run setup` has run there. A worktree created before this existed must be rebased and set up again.
- The block owns its variables: an earlier line in `.env` setting one of them (a port, an address, the database URL) is commented out and reported.
- Run `mise run worktree:clean` before deleting a worktree to remove its containers and volumes. It never touches the main checkout's.
- Grafana, Loki and Prometheus are one shared set, started from the main checkout. A worktree's backend does not appear there.

Seeing the logs: `mise run dev` prints the backend's log in the terminal, one JSON line per event, at `debug` level (set `HOMEGANIZR_LOG_LEVEL=info` for what production writes). To read them in Grafana, the backend must run as a container, because the collector reads container output: stop `mise run dev`, then `mise run obs:up` and `docker compose --profile app up -d --build backend`, and open Grafana at http://localhost:3000 (development login `admin` / `admin`), then Explore, and choose the Loki data source. The container also runs at `debug` unless `HOMEGANIZR_LOG_LEVEL` is set. The standard the log follows is in [`docs/architecture.md`](docs/architecture.md), "Logging".

The backend binary has three subcommands: `serve`, `migrate` (`up`, `down`, `status`) and `version`. It is configured by flags, by `HOMEGANIZR_*` environment variables, or by a file given with `--config`.

## Documentation

The `docs/` folder is an Obsidian vault and plain Markdown; start at [docs/index.md](docs/index.md).

- [Product specification](docs/product.md) — what the app does and the scheduling rules.
- [Design brief](docs/design-brief.md) — the retro neon direction and its constraints.
- [Architecture](docs/architecture.md) — requirements, layers, tenancy, real-time events and open decisions.
- [Deployment](docs/deployment.md) — what an operator must prepare, starting with the two database users.
- [How work is organised](docs/workflow.md) — vertical slices, one pull request per slice, agent roles.
- [Review report template](docs/review-report.md) — the format every reviewing agent must use.
- [Rules for agents](AGENTS.md) — what any agent working here must follow.

## Layout

| Path | Contents |
|---|---|
| `api/` | The OpenAPI contract. Every change starts here. |
| `backend/` | The Go server. |
| `web/` | The React app. |
| `ops/` | Configuration for the observability services. |
| `docs/` | Product and design documentation. |
| `design/mockups/` | Static HTML mockups, one folder per design direction. |
| `assets/` | Project icon. |

## Licence

[MIT](LICENSE).

Created in [T3 Code](https://t3.codes).
