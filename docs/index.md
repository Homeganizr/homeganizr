# Homeganizr documentation

This folder is an [Obsidian](https://obsidian.md) vault: open `docs/` as a vault to browse it with backlinks and the graph. It is also plain Markdown, so it reads the same on GitHub. Links are standard relative Markdown links, never wikilinks, so they work in both.

| Document | What it answers |
|---|---|
| [Product specification](product.md) | What the app does, the scheduling rules, the screens. |
| [Design brief](design-brief.md) | The arcade look, its tokens and its constraints. |
| [Architecture](architecture.md) | Requirements, layers, tenancy, logging, translations, stack. |
| [How work is organised](workflow.md) | Vertical slices, stacked pull requests, agent roles, order of work. |
| [Review report template](review-report.md) | The format every reviewing agent must use. |
| [Deployment](deployment.md) | What an operator must prepare. |

Rules for this vault:

- Every document starts with a status line saying what is built and what is only planned.
- The orchestrator is the only writer. Everyone else reports what needs to change.
- Per-user Obsidian state (open panes, window layout) is not committed; shared settings in `.obsidian/app.json` are.
