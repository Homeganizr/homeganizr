# Homeganizr — how work is organised

Status: process set by the owner on 2026-12-05. The issues, the `v0.1.0` milestone and the project board (https://github.com/orgs/Homeganizr/projects/1) exist, and one pull request per slice replaced stacks on 2026-12-07.

Everything is tracked with GitHub's own tools, in `Homeganizr/homeganizr`.

## Features are vertical slices

A feature is not done until a person can see it and try it in the app. Work is never "all the API first, the UI later".

- Each feature is one issue, labelled `slice`, written from the member's point of view, with a "How to try it" section.
- A slice delivers, together: the contract change, the backend, the MCP tools that come with the contract, the screen, and its tests.
- Work that has no screen of its own (tooling, generators) is labelled `foundation` and kept as small as possible. It is justified by the slice that needs it.

## Issues, milestones, versions

| Tool | Use |
|---|---|
| Issues | One per slice or foundation item. Bugs and follow-ups found in review become issues, not comments that get lost. |
| Milestones | One per version. `v0.1.0` is the first usable version: every screen in [[product#Screens in v1]] working. |
| Project board | One board for the repository: Backlog, Ready, In progress, In review, Done. |
| Releases | A version is a git tag `vX.Y.Z` with a GitHub release and generated notes. Versions follow semantic versioning. |

## Order of work

1. The foundation pull request: docs, mockups, skeleton, scheduling engine, MCP generator, app shell and the fixes from the first reviews.
2. **Logging** to the standard in [[observability#Logging]], across everything already built. Done.
3. **Translations**, front and back, across everything already built.
4. The slices, in issue order. From here on, every slice arrives logged and translated; a pull request with literal text or silent code paths is sent back. Literal text, a missing translation and an unused key fail lint or the tests.

Logging and translations come first because both touch every file: the later they are added, the more there is to rework.

## Pull requests

- Nothing lands on `main` except through a pull request.
- **A slice is delivered as one pull request** (owner's decision, 2026-12-07). Its commits are in the order the work builds on itself, so the pull request can be read commit by commit:
  1. the contract (`api/openapi.yaml`) and everything generated from it;
  2. the database migration and queries;
  3. the backend: repository, service, handler;
  4. the screen;
  5. end-to-end tests;
  6. the docs.
- Slices were first delivered as stacks of five small pull requests. That was dropped: the owner tries and merges a slice as a whole, and keeping every layer green and rebased on its own cost more rework than the smaller diffs saved.
- Fixes that answer a review are added as new commits, not folded into earlier ones, so a reviewer can see what changed since the last round.
- Foundation items and bug fixes stay small: one issue, one pull request. Several unrelated ones are separate pull requests, not one.
- Issue and pull request numbers are never written into files, commit messages, descriptions or comments (owner's rule, 2026-12-05): numbers change, as they did when the repository was recreated. Refer to work by its title.
- The one exception, also the owner's rule (2026-12-05): every pull request description ends with a `Fixes #<number>` line naming its issue. That line closes the issue and moves it on the board when the pull request merges; linking through GitHub's linked-issues field alone left issues out of step. No other number appears in the description.
- Every pull request says how to try the change, and includes a screenshot or recording when it touches the UI.
- **A pull request is handed over green** (owner's rule, 2026-12-07). The orchestrating thread makes sure the `ci` check and the browser tests have passed on the pull request's latest commit before it says it is ready. A run still going, cancelled or skipped does not count. A check that cannot be made green is the first thing the thread reports.
- The owner merges. Agents never merge, unless the owner tells a thread to merge its own pull request. Then the thread merges it once it is green, and afterwards checks that the `ci` and `e2e` runs on `main` pass; a red `main` after its merge is that thread's next task.

## Agents

The orchestrator hands each piece of work to a role. Role definitions are in `.claude/agents/`; the rules common to all are in `AGENTS.md`. How to orchestrate (briefs, model choice, running a slice and a review) is the `orchestrator` skill in `.claude/skills/orchestrator/`.

| Role | Does | Model |
|---|---|---|
| `backend-dev` | Go code for a slice, with tests | Sonnet |
| `backend-reviewer` | Reviews Go changes: correctness, layering, context use, tests | Opus |
| `frontend-dev` | React code for a slice, from the arcade mockups, with tests | Sonnet |
| `frontend-reviewer` | Reviews React changes: data flow, accessibility, tokens, tests | Codex `gpt-6.2-sol`, medium effort |
| `database-reviewer` | Reviews migrations and SQL: safety, indexes, tenancy rules | Opus |
| `security-reviewer` | Reviews a change for auth, tenancy isolation, input handling, secrets | Opus |
| `review-summarizer` | Reads the reviewers' report files, merges them into one consolidated report, posts a single comment, and gives the orchestrator a short summary | Sonnet |
| `qa` | Runs the app, tries the slice as a member would, writes end-to-end tests | Sonnet (Codex on trial, see below) |
| `design-reviewer` | Screenshots the built screen in a browser and compares it with the mockup | Sonnet |
| `translator` | Fills in missing French and Spanish text after each change, looking at the screen each text appears on | Sonnet |
| `integrator` | Git and GitHub mechanics: commits, pull requests and their descriptions, pre-push checks, issue and board upkeep | Sonnet |
| `docs-checker` | Compares code with the docs and reports mismatches to the orchestrator | Haiku |

Rules:

- The author of a change never reviews it. Reviewers report findings; the author role fixes them.
- A review runs in three steps. The orchestrator picks the reviewers from the rule below and launches them in parallel. Each reviewer writes its report, in the template in [[review-report]], to a file. The `review-summarizer` reads those files and posts **one** consolidated report per pull request.

  ```mermaid
  flowchart TD
      PR[Pull request ready for review] --> Pick[Orchestrator picks reviewers by what the change touches]
      Pick --> Rev[Reviewers run in parallel, each writes a report file]
      Rev --> Sum[review-summarizer posts one consolidated comment]
      Sum --> Dec{Findings?}
      Dec -- none --> Owner[Owner tries it and merges]
      Dec -- small --> Fix[Author role fixes, with a test]
      Dec -- sizable, cannot be fixed now --> Issue[Integrator opens an issue]
      Issue --> Owner
      Fix --> Round{Substantial fix, and fewer than three rounds so far?}
      Round -- yes --> Pick
      Round -- no --> Owner
  ```

- The orchestrator does not read the individual reports; it works from the summarizer's short summary. This keeps the orchestrator's attention for decisions. The full evidence is in the posted comment for anyone who needs it.
- Report files are working files, kept outside the repository and not committed.
- **At most three review rounds per pull request** (owner's rule, 2026-12-06). A round is one set of reviewers plus the fixes that answer it. A slice is one pull request, so that is three rounds for the slice. After a pull request's third round no further review of it is launched: small leftovers are fixed without another review, and it goes to the owner.
- **Sizable findings that cannot be fixed now become GitHub issues** (same rule). In any round, a finding that is large, belongs to a later slice, or would need its own design is not squeezed into the current pull request: the integrator opens an issue for it, labelled and on the board, and the consolidated comment names it by title. Nothing is deferred by leaving it in a comment.
- A must-fix that is still open after the third round is not deferred quietly: the orchestrator puts it to the owner, who decides between one more fix and an issue.
- The first reviews, on the skeleton and the scheduling engine, were posted as four individual reports and predate this rule.
- Which reviews a pull request gets depends on what it touches: Go → backend review; `web/` → frontend review, and design review if a screen changed; migrations or SQL → database review; auth, tenancy, tokens, MCP or anything reading request input → security review. QA runs once per slice, on its pull request. QA records a video of the app being used only once, when every round of review and fixes is finished and the pull request is ready for the owner to look at; never during the rounds, since the screens may still change (owner's rule, 2026-12-05). The video is shown to the owner and is never committed or uploaded. The translator runs after any change that adds or alters text a person reads, before QA.
- The orchestrator does no hands-on work (owner's rule, 2026-12-05): it chooses, briefs and coordinates agents. Code, configuration, git and GitHub mechanics all go to a role.
- The orchestrator owns product decisions and all documentation, and updates the docs in the same pull request as the change.
- The orchestrator picks a stronger model for a hard piece of work, and never a top-tier model for a subagent, on any provider: no Fable or Mythos on Claude, no Astra on Codex. Orchestrating threads themselves run on Fable (owner's choice, 2026-12-06).
- **Some roles run on Codex, to spare Claude usage** (owner's decision, 2026-12-06). Frontend review runs on Codex `gpt-6.2-sol` at medium effort. QA runs on the same model as a one-time trial on the "Live updates over WebSocket" slice; until the owner decides from that trial, QA stays on Sonnet elsewhere. Everything else stays on Claude. The owner's Codex plan is small: one Codex task at a time, medium effort, never Astra.
- A Codex agent does not load `.claude/agents/`. Its brief names the role file to read and follow (for example `.claude/agents/frontend-reviewer.md`), along with `AGENTS.md` and, for a reviewer, `docs/review-report.md`. It writes its report file like any reviewer and the `review-summarizer` consolidates it.

## Repository settings

The repository is public, under the MIT licence.

| Setting | State |
|---|---|
| `main` | Protected by the ruleset "Protect main": changes arrive through a pull request (no approval required, since the owner authors them), no force push, no deletion. |
| Secret scanning and push protection | On. GitHub blocks a push that contains a recognised secret. |
| Browser tests | The `e2e` workflow runs the Playwright specs on every push to `main`. On a pull request they run only on request: add the label `run-e2e`; the workflow removes the label and runs the tests once. Add it again to run them again. (Owner's rule, 2026-12-05.) |
| Dependabot alerts | On. Automatic security updates are off. |
| CI | The `ci` workflow runs lint, tests, build, the generated-code check, the secret scan and the [[development#Local tooling\|Go vulnerability check]] once per pull request update and on every push to `main`. A newer push cancels the previous run. It starts a PostgreSQL service, runs the migrations up, down and up again, and runs the database tests against it. The Go test results appear in the job summary, and the JUnit report is kept as an artifact. In CI (`CI=true`) a database test that cannot reach PostgreSQL fails; locally, without Docker, it is skipped. |

## Not set up yet

- Requiring the CI check before a merge. CI runs on every push and pull request, but the rule protecting `main` does not require it to pass yet.
- The board's columns are GitHub's defaults (Todo, In progress, Done), not yet the five listed above.
- The `qa`, `database-reviewer` and `docs-checker` roles have not been exercised yet. The `translator` ran for the first time on the translations work; its first output was read by a separate reviewer fluent in French and Spanish, which found real faults, so a first translation of a new kind of text gets such a read.
