# Homeganizr — how work is organised

Status: process set by the owner on 2026-12-05. The issues and milestones exist on GitHub. The project board and the stacked-PR tool are not set up yet (see "Not set up yet").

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
| Milestones | One per version. `v0.1.0` is the first usable version: every screen in `product.md` working. |
| Project board | One board for the repository: Backlog, Ready, In progress, In review, Done. |
| Releases | A version is a git tag `vX.Y.Z` with a GitHub release and generated notes. Versions follow semantic versioning. |

## Pull requests and stacks

- Nothing lands on `main` except through a pull request.
- A slice is delivered as a **stack** of small pull requests, each reviewable on its own and each leaving the build green. The usual order:
  1. the contract (`api/openapi.yaml`) and everything generated from it;
  2. the database migration and queries;
  3. the backend: repository, service, handler;
  4. the screen;
  5. end-to-end tests.
- The stack is managed with GitHub's stacked pull requests (`gh stack`).
- Every pull request links its issue, says how to try the change, and includes a screenshot or recording when it touches the UI.
- The owner merges. Agents never merge.

## Agents

The orchestrator hands each piece of work to a role. Role definitions are in `.claude/agents/`; the rules common to all are in `AGENTS.md`.

| Role | Does | Model |
|---|---|---|
| `backend-dev` | Go code for a slice, with tests | Sonnet |
| `backend-reviewer` | Reviews Go changes: correctness, layering, context use, tests | Opus |
| `frontend-dev` | React code for a slice, from the arcade mockups, with tests | Sonnet |
| `frontend-reviewer` | Reviews React changes: data flow, accessibility, tokens, tests | Sonnet |
| `database-reviewer` | Reviews migrations and SQL: safety, indexes, tenancy rules | Opus |
| `security-reviewer` | Reviews a change for auth, tenancy isolation, input handling, secrets | Opus |
| `qa` | Runs the app, tries the slice as a member would, writes end-to-end tests | Sonnet |
| `design-reviewer` | Screenshots the built screen in a browser and compares it with the mockup | Sonnet |
| `docs-checker` | Compares code with the docs and reports mismatches to the orchestrator | Haiku |

Rules:

- The author of a change never reviews it. Reviewers report findings; the author role fixes them.
- Which reviews a pull request gets depends on what it touches: Go → backend review; `web/` → frontend review, and design review if a screen changed; migrations or SQL → database review; auth, tenancy, tokens, MCP or anything reading request input → security review. QA runs once per slice, on the top of the stack.
- The orchestrator owns product decisions and all documentation, and updates the docs in the same stack as the change.
- The orchestrator picks a stronger model for a hard piece of work, and never the top-tier model.

## Not set up yet

- The project board: the command-line login lacks the permission to manage projects.
- `gh stack`: GitHub's official extension is not installed.
- No code is on GitHub yet. The work done so far is local and uncommitted.
- Branch protection on `main`.
