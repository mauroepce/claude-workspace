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

## 2 — Adoption as a separate skill, not an onboarding step

*Captured: 2026-12-13 | Confidence: High*

**Decision:** Add `/adopt` as a separate skill that inspects an existing workspace, recommends a subset of toolkit capabilities, and installs only the chosen ones through `install-personal.sh --only`.

**Alternative considered:** (a) fold adoption into `/onboard` and ask about installation during onboarding; (b) split the marketplace into one plugin per capability group and let the plugin system handle selection; (c) keep the all-or-nothing installer and document manual cherry-picking.

**Why this won:**
- Separation of concerns: `/onboard` understands a codebase; `/adopt` equips the workspace. Mixing them would make onboarding write to `~/.claude` and re-run with side effects.
- The curl installer already owns download, backup and legacy cleanup; `--only` reuses that mechanism instead of adding a second installer or trusting the model to copy files.
- A single TSV catalog keeps the recommendations, the installer and the validator aligned, and `/adopt` can bootstrap itself with `--only adopt`.
- It lowers the entry barrier: a colleague can try one capability — the workspace layer, or `/todo` + `/kanban` — without installing 20 skills.

**Trade-off / known cost:**
- v1 does not auto-merge a colliding skill, rename one, or install at project scope. Those remain manual decisions, which is safer but less magical.
- Selective installs can leave soft cross-references pointing at skills the user did not install. The catalog covers hard dependencies; skills must still degrade gracefully when a sibling is absent.
- One more command and one more catalog file to maintain; the validator cross-check is the mitigation.

---
