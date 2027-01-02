<img src="assets/icon.svg" width="64" height="64" alt="">

# homeganizr

An app for running a house: household tasks with flexible scheduling, and no blame. It is written in Flutter: it runs in a browser, and on phones and tablets.

The first person sets the household up with the server's setup code, and the others join by invite. Members schedule tasks and act on them from Now and Upcoming, and say where things are kept in a tree of places. Tasks can be one-off or repeat after completion or on a calendar. The full screen inventory and planned features are in the [product specification](docs/product.md#screens-in-v1).

## Getting started

You need Git, [mise](https://mise.jdx.dev) and Docker. Start Docker before running the setup below. mise provides the pinned runtimes and project tools.

```sh
mise install
if [ ! -e .env ]; then cp .env.example .env; fi
mise run setup
mise run db:up
mise run migrate
mise run dev
```

`mise run db:up` starts PostgreSQL, Valkey, Mailpit and the tests' object store. In the main checkout, open the app at <http://localhost:5180> and the Mailpit inbox at <http://localhost:8025>. The backend listens on port 8080. The first visit opens the setup screen: in development the setup code is `homeganizr-dev-only`, and `mise run app:member` does the setup for you ([Local development](docs/development.md)). In a linked worktree, use the URLs printed by setup. That task writes the worktree's Compose project and port settings to `.env`, so copy the example first and keep the generated file afterward.

### Common tasks

| Task | What it does |
|---|---|
| `mise run generate` | Regenerates API types, MCP tools, typed SQL, repository wrappers, the app's API client, texts and providers, and the other generated files. |
| `mise run test` | Runs the backend tests through gotestsum (one line per package, failures grouped at the end), then the Flutter app's tests, then the tests of the CI scripts. |
| `mise run lint`, `mise run build` | Checks the Go backend, the browser tests and the Flutter app, that no released migration changed, and that the contract breaks no released app; builds the Flutter app, then the server with the app inside. |
| `mise run check-generated` | Fails if generated code is out of step with its sources. |
| `mise run secrets` | Scans the working tree and history reachable from `HEAD`. The hook enabled by setup scans staged changes. |
| `mise run e2e:install`, `mise run e2e` | Installs the test browser inside the project, then runs the browser tests against the release build inside the real server, with a real database (needs Docker). Run `e2e:install` again after each `setup`. |
| `mise run obs:up` | Starts the shared development observability stack from the main checkout. |
| `mise run db:down` | Removes this checkout's Compose containers and network. Keeps their data volumes. |

See [Local development](docs/development.md) for worktree isolation, browser tests and Grafana. See [Architecture](docs/architecture.md#go-conventions) for backend configuration.

## Documentation

The `docs/` folder is an Obsidian vault and plain Markdown; start at [docs/index.md](docs/index.md).

- [Product specification](docs/product.md) — what the app does and the scheduling rules.
- [Design brief](docs/design-brief.md) — the retro neon direction and its constraints.
- [Architecture](docs/architecture.md) — requirements, layers, stack and links to the technical notes.
- [Deployment](docs/deployment.md) — what an operator must prepare, starting with the two database users.
- [Guide](guide/README.md) — how to use the app and how to run a server, for people who are not developers.
- [How work is organised](docs/workflow.md) — vertical slices, one pull request per slice, agent roles.
- [Review report template](docs/review-report.md) — the format every reviewing agent must use.
- [Rules for agents](AGENTS.md) — what any agent working here must follow.
- [Contributing](CONTRIBUTING.md) — what a contribution needs, AI-written ones included, and what to expect from the review.

## Layout

| Path | Contents |
|---|---|
| `api/` | The OpenAPI contract. Every change starts here. |
| `backend/` | The Go server. |
| `app/` | The Flutter app. Start at `app/README.md`. |
| `e2e/` | The browser tests. |
| `deploy/` | The Docker Compose stack for running the app on one host. |
| `ops/` | Configuration for the observability services. |
| `guide/` | The guide for household members and for the person who runs a server. |
| `docs/` | Product and design documentation. |
| `design/mockups/` | Static HTML mockups, one folder per design direction. |
| `assets/` | The SVG sources of the app's icons. `mise run app:icons` makes every size from them. |

## Licence

[MIT](LICENSE).

Created in [T3 Code](https://t3.codes).
