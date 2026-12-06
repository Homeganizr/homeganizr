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

- **Write for someone exploring** (owner's request, 2026-12-06). The vault is meant to be read and wandered through by people, in Obsidian's graph view and through backlinks, not only searched by agents.
- **Link.** When a document mentions something another document defines, link to that document. Links are what the graph and the backlinks pane are made of; a document nothing links to is invisible there. Use relative Markdown links and name the section in words ("see Miss policy in the [product specification](product.md)"). Do not link to a heading anchor: Obsidian and GitHub write anchors differently, so one of the two would break.
- **Draw.** When a flow, a sequence or a set of states is easier to see than to read, add a Mermaid diagram (a fenced `mermaid` block). It renders in Obsidian and on GitHub. Keep the rule in prose or a table next to it: the text decides, the diagram illustrates, and when they disagree the text wins and the diagram is fixed.
- **Keep diagrams small.** One idea per diagram, about a dozen boxes at most, labels in the same words as the text. No colours that carry meaning: they do not survive themes.
- **One topic per document, when a document grows.** A new topic that stands on its own gets its own file, a row in the table above, and links to and from the documents it relates to. Small linked documents make a useful graph; one long document makes a single dot.
- Every document starts with a status line saying what is built and what is only planned.
- The orchestrator is the only writer. Everyone else reports what needs to change.
- Per-user Obsidian state (open panes, window layout) is not committed; shared settings in `.obsidian/app.json` are.
