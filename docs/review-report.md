# Review report template

Every reviewing role (`backend-reviewer`, `frontend-reviewer`, `database-reviewer`, `security-reviewer`, `design-reviewer`, `qa`) writes its report in exactly this format to a file. Individual reports are **not** posted, and the orchestrator does not read them. The `review-summarizer` reads the files, merges them into one consolidated report per pull request (format at the end of this document) and posts that as a single comment.

Rules:

- Keep every heading, in this order. Write "None." under a heading that has nothing; never drop it.
- One finding per row. A finding without a location and a concrete scenario is not a finding; leave it out or put it under "Questions".
- Report only what you verified by reading or running the code. Say how.
- Severity is one of three words, used exactly:
  - **must fix** — wrong behaviour, data exposure, data loss, or a broken rule from `AGENTS.md`. Blocks the merge.
  - **should fix** — a real weakness that does not break anything today.
  - **note** — an observation or a small improvement. Never blocks.
- The verdict follows from the findings: any "must fix" means "changes required".

## Template

```markdown
## <role> review of #<pull request number>

**Verdict:** approve | approve with fixes | changes required
**Commit reviewed:** <short sha>
**Reviewed:** <files or areas covered>
**Not reviewed:** <what you left out, and why>

### How I checked

- `<command or action>` — <result>

### Findings

| # | Severity | Where | What is wrong | Scenario that shows it | Suggested fix |
|---|---|---|---|---|---|
| 1 | must fix | `path/file.go:42` | … | … | … |

### Checked and found sound

- <the risky things you looked at specifically and found correct>

### Could not check

- <what you were unable to verify, and what would be needed>

### Questions

- <anything that needs a product or design decision>

### Documentation

- <statements in `docs/`, `README.md` or `AGENTS.md` that this change makes wrong or incomplete>
```

## Consolidated report

Written by the `review-summarizer` from the individual report files, and the only thing posted on the pull request.

```markdown
## Review of #<pull request number>

**Verdict:** approve | approve with fixes | changes required
**Commit reviewed:** <short sha>
**Reviewers:** <roles that reviewed, each with its own verdict>
**Not covered by any reviewer:** <areas, or "None.">

### Must fix

| # | Found by | Where | What is wrong | Scenario that shows it | Suggested fix |
|---|---|---|---|---|---|

### Should fix

| # | Found by | Where | What is wrong | Scenario that shows it | Suggested fix |
|---|---|---|---|---|---|

### Notes

| # | Found by | Where | Observation |
|---|---|---|---|

### Checked and found sound

- <merged from all reviewers>

### Could not check

- <merged from all reviewers>

### Questions for the owner

- <merged; where reviewers disagree, both positions>

### Documentation

- <merged>
```

Rules for the consolidated report:

- The same defect found by several reviewers appears once, with every finder credited.
- Severity disagreements resolve to the higher severity, and the row says so.
- Nothing is dropped. A finding the summarizer believes is wrong stays, marked "disputed" with the reason.
- A report file that is missing, empty or off-template is named at the top of the consolidated report.
- The verdict is the strictest individual verdict.

## Additions per role

| Role | Extra requirement |
|---|---|
| `design-reviewer` | Each finding's "Scenario" names the screen, width and state, and the "Where" column links both screenshots (built and mockup). Severity words map as: breaks the design → must fix; noticeable → should fix; minor → note. |
| `qa` | Each finding's "Scenario" is numbered steps to reproduce, with expected and actual result. Add a "Flows tried" list under "How I checked". |
| `security-reviewer` | Each "must fix" includes the request or steps that exploit it, and its impact. |
| `database-reviewer` | "How I checked" includes the result of running the migration up, down and up again. |
