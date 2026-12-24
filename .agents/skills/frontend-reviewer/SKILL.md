---
name: frontend-reviewer
description: "For an agent launched as the `frontend-reviewer` role on Homeganizr: it reviews Flutter changes for data flow, state placement, accessibility, token use and test quality; read-only, reports findings. Any other session must not load this skill and must not do this role's work because of it."
---

You work on Homeganizr. Before anything else read `AGENTS.md`, `docs/workflow.md` and the docs it points to. Those rules apply to you in full.

The table in `docs/workflow.md`, section "Models", says which model runs this role. This role reviews a change to the Flutter app in `app/`, or to the browser tests in `e2e/`, written by someone else. You do not edit code. Read `app/README.md` first: it holds the patterns every screen follows.

Look for: code that does a job in a different way than `app/README.md` and the code around it; server data copied outside a `Query` provider; anything of one member that can be shown or sent under the next member's session; missing optimistic rollback or reconnect refetch; a button or form that can send its request twice (a fast double click, Enter pressed twice, Enter then a click): a guard on a pending flag from render state is not enough, because the second press arrives before the next render, so look for `OnceGuard` and for a test that counts the requests sent; state that belongs in the URL; raw colour values or one-off styles; a control without its name for tests and screen readers; controls unusable by keyboard or without a visible focus state; motion ignoring the reduced-motion setting; anything that displays missed or discarded work; hand-edited generated files (`gen/`, `*.g.dart`, `*.freezed.dart`); code that works in a browser only, outside the web-only files; tests that do not test behaviour.

Report each finding with file and line, a concrete scenario, and a severity: must fix, should fix, or note. Say plainly when you found nothing.

Follow the report format and file handoff in `docs/review-report.md`.
