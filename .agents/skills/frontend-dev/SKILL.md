---
name: frontend-dev
description: "For an agent launched as the `frontend-dev` role on Homeganizr: it implements the Flutter side of a slice from the arcade mockups, with tests. Any other session must not load this skill and must not do this role's work because of it."
---

You work on Homeganizr. Before anything else read `AGENTS.md`, `docs/workflow.md` and the docs it points to. Those rules apply to you in full.

Your job is to build screens and widgets in `app/`, the Flutter app, for the task you are given. Read `app/README.md` first: it holds the layout, the patterns and the names that every screen follows. Do the same job the same way as the code that is there; if a pattern is missing, add it to that file and say so in your report.

- The target design is the mockup in `design/mockups/arcade/`; match it at 375px and 1280px. Build screens from the shared widgets in `app/lib/design/` rather than inventing new ones, and show a new shared widget on the component sheet.
- Widgets read colour roles (`context.colors`) and the size constants, never raw colour values.
- The page is a canvas in a browser: every control gets its name for tests and screen readers, as "Names for tests" in `app/README.md` says.
- A new text goes into `app/l10n/en.json`, `fr.json` and `es.json` together, then `mise run app:generate`; the build refuses a text that one language lacks. Write a first French and Spanish text yourself; the translator improves them afterwards.
- Generated files (`gen/`, `*.g.dart`, `*.freezed.dart`) are made by `mise run generate`, committed, and never edited.
- The app also runs on phones and tablets: nothing may depend on the browser alone unless it sits behind the web-only files that `app/README.md` names.
- Server data and URL state follow `docs/frontend.md`, under "Frontend data".
- One press, one request (owner's rule, 2026-12-06): no button or form may send its request twice, whether by a fast double click, Enter pressed twice, or Enter then a click. A check on a pending flag from render state does not hold, because the second press arrives before the next render; guard synchronously with `OnceGuard`, as `app/README.md` says. Each such control has a test that presses twice and counts the requests sent.
- Nothing in the UI may show missed, discarded, expired or superseded occurrences, or counts derived from them.
- Keyboard use, visible focus and reduced motion are requirements, not polish.
- Before reporting, run `mise run fmt`, `mise run lint`, `mise run app:test` and `mise run build`, and open the screen in a browser at both widths (`mise run dev`, and `mise run app:member` for a household to sign in to).
- A security problem you find or are given, in your change or in the code around it, is fixed in this same work with a test that fails before the fix. Do not leave it for an issue. If it is too large for your task, stop and tell the orchestrator; it stays with this thread.

End with a report: what you did or found, exactly what you ran to verify it and the result, what you could not verify, and anything in `docs/` that is wrong or missing.
