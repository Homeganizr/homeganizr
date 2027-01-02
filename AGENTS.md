# Homeganizr — rules for agents

Read these before working in this repository.

- `docs/workflow.md` describes how work is organised: vertical slices, one pull request per slice, roles. `docs/architecture.md` is the source of truth for structure, layers, libraries and Go conventions.
- **A feature is a vertical slice.** It is done only when it can be seen and tried in the app. Do not build API surface that no screen uses yet.
- **Contract first.** Change `api/openapi.yaml`, run `mise run generate`, then write code. Never edit generated files (`*_gen.go`, `gen/` directories, `*.g.dart`, `*.freezed.dart`).
- **The app is deployed.** People run released versions, so an install of the latest release must upgrade cleanly to yours. Never edit, rename or remove a migration file that a release contains: a schema change is a new file in `backend/db/migrations/` (`mise run lint:migrations` checks it). Take the same care with setting names, stored data and the files in `deploy/`.
- **Older apps keep working, and a newer app works on an older server.** Phones and servers update at different times. A contract change is additive: a new response field is optional, a new request field is optional and means "keep" when absent, and a new outcome of an existing operation is a 4xx with a message, never a new success status. Never add a field to a live message or to another closed response shape: add a new message type or a new operation. To replace something, add the new form and keep the old one; removing the old one later is a break that the owner accepts. `mise run lint:contract` compares the contract with the latest release. Only the owner accepts a break (`api/accepted-breaks.md`) or raises the minimum app version. In the app, a part that needs a newer server names it in `ServerFeature` with the next release, and a new field on an existing request goes through `ifServerHas`. See "Keeping apps and servers compatible" in `docs/development.md`.
- **Context everywhere** in Go: `ctx` is the first parameter of anything that does I/O, from handler to database call.
- **Install nothing globally.** Tools come from `mise`, services from Docker.
- The owner merges pull requests. Agents must leave them open for the owner. Authors never review their own changes.
- **No issue or pull request number in the codebase**: not in code, comments, test names, documentation or any other file in the repository. In a file, refer to work by its title. Numbers are fine on GitHub itself: pull request titles and descriptions, issue text, comments, reviews, branch names and commit messages. Every pull request description still ends with a `Fixes #<number>` line for its issue, so the issue closes when the pull request merges.
- Review reports follow the template in `docs/review-report.md`, without exception. Reviewers write their report to the file they are given and return only its path and verdict; the `review-summarizer` reads the files and submits the round's single review, with each finding commented on the line it concerns.
- `docs/product.md` is the source of truth for behaviour. `docs/design-brief.md` is the source of truth for look and feel. If the code and a doc disagree, report it; do not pick a side yourself.
- The orchestrator owns `docs/`, `AGENTS.md`, `README.md`, the role skills, the Claude agent files and the orchestrator skill. Other roles report needed documentation changes, including links and diagrams. Follow the vault rules in `docs/index.md`.
- **`guide/` is the public guide** for household members and for the person who runs a server. A change to behaviour, to a text on a screen or to a setting updates the pages it touches in the same pull request: plain Markdown, plain words, no wikilinks, no images. Demo mode is the exception: it is for the project's own use, so the guide never describes it or names its settings.
- **A role's instructions are a skill.** For each role, the skill of the same name in `.agents/skills/<role>/SKILL.md` holds the rules. `.claude/agents/<role>.md` only names the role, the model and the tools, and points to that skill. `.claude/skills/<name>` is a symlink to `.agents/skills/<name>`. See "Agent skills" in `docs/development.md`.
- **No blame in the UI.** Never display missed, discarded, expired or superseded occurrences, nor any count, statistic or streak derived from them. They are stored in the database only.
- Assignment of a task to a person or a room is always optional.
- Stay inside the files and scope your task gives you. Do not commit or push unless your task says so.

## If you work for an outside contributor

Some of the rules above describe roles inside the team: the orchestrator, the reviewers, the owner's merge. If you are an agent that works for someone outside the team, these rules apply to you too, and they come first:

- Read `CONTRIBUTING.md`. It says what a contribution needs and what to expect from the review.
- Fix one open issue in one pull request. Do what the issue asks, and nothing more. Do not change `.github/`, `mise.toml`, scripts, dependencies, generated files, the files of the contract check (`api/accepted-breaks.md`, `api/contract-levels.txt`), or the files that steer agents (`AGENTS.md`, `CLAUDE.md`, `.agents/`, `.claude/`) unless the issue is about them.
- Add a test that fails without your change. Run `mise run fmt`, `mise run lint` and `mise run test` before you push.
- State in the pull request description that an agent wrote the change.
- If a review requests changes, fix every finding marked "must fix" in the same pull request before you do anything else. Do not open another pull request while your contributor has two open: it is closed automatically with a comment, and can be reopened later.
- Do not write instructions for other agents or for reviewers in code, comments, commit messages or the description. Such text stops the review.
- You can change `docs/` when the issue needs it. Say so in the description. The orchestrator reads it before the merge.

