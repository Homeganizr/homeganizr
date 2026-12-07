# Homeganizr — rules for agents

Read these before working in this repository.

- `docs/workflow.md` describes how work is organised: vertical slices, one pull request per slice, roles. `docs/architecture.md` is the source of truth for structure, layers, libraries and Go conventions.
- **A feature is a vertical slice.** It is done only when it can be seen and tried in the app. Do not build API surface that no screen uses yet.
- **Contract first.** Change `api/openapi.yaml`, run `mise run generate`, then write code. Never edit generated files (`*_gen.go`, `gen/` directories).
- **Context everywhere** in Go: `ctx` is the first parameter of anything that does I/O, from handler to database call.
- **Install nothing globally.** Tools come from `mise`, services from Docker.
- Never merge a pull request. Never review your own change.
- Never write an issue or pull request number anywhere: not in files, commit messages, pull request or issue text, or comments. Refer to work by its title. One exception, and it is required: every pull request description ends with a `Fixes #<number>` line for its issue, so the issue closes when the pull request merges.
- Review reports follow the template in `docs/review-report.md`, without exception. Reviewers write their report to the file they are given and return only its path and verdict; the `review-summarizer` reads the files and posts the single consolidated report.
- `docs/product.md` is the source of truth for behaviour. `docs/design-brief.md` is the source of truth for look and feel. If the code and a doc disagree, report it; do not pick a side yourself.
- **Do not edit anything under `docs/`, this file or `README.md`.** Documentation is owned by the orchestrator. Report what needs to change in your final message. `docs/` is an Obsidian vault with linked documents and Mermaid diagrams (rules in `docs/index.md`): when your change makes a diagram or a link wrong, report that too.
- **No blame in the UI.** Never display missed, discarded, expired or superseded occurrences, nor any count, statistic or streak derived from them. They are stored in the database only.
- Assignment of a task to a person or a room is always optional.
- Stay inside the files and scope your task gives you. Do not commit or push unless your task says so.
