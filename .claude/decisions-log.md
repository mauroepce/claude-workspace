# Decisions log — claude-workspace

Captured by `/decision`. Each entry follows: decision → alternative → reason → confidence → trade-off.

---

## 1 — Kanban board as a separate skill linked from /todo

*Captured: 2026-12-13 | Confidence: High*

**Decision:** Add `/kanban` as a separate skill that maintains a persistent Markdown board under `.claude/kanban/` for complex work, linked from the parent `/todo` task instead of duplicating its cards.

**Alternative considered:** (a) extend `/todo` with Kanban columns in the same file; (b) use Kanban only as an ephemeral planning view and persist only the resulting milestones in `/todo`.

**Why this won:**
- Separates responsibilities: `/todo` keeps the cross-session focus and coarse milestones; `/kanban` holds the execution cards and their dependencies.
- Avoids maintaining a second status per card in the todo file, which would drift.
- Keeps `/todo` simple for small tasks while giving complex work a visible execution board.

**Trade-off / known cost:**
Two files can lose sync if the link is edited manually. The board is suggested only for complex work to avoid ceremony, and the skills update the link on create, link, and archive.

---
