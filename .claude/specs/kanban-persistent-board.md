# Spec: /kanban persistent Markdown board for complex tasks

Date: 2026-12-13
Status: implemented — pending commit

## Verification (2026-12-13)

- `bin/validate-commands.sh`: 19 skills checked, 0 errors, 0 warnings.
- `bash -n bin/install-personal.sh`: syntax OK.
- `git diff --check`: no whitespace errors.
- Manual review resolved the board-template, link-ownership, and complexity-threshold contradictions found in the first pass.

## Why now (Q2)

Large tasks are currently flattened into a `/todo` milestone list. That works for tracking focus across sessions, but it hides dependencies, parallel work, and the next executable step. The user wants a persistent Kanban board that can coexist with `/todo` and be proposed when the agent detects complex work.

## Changes / does NOT change (Q3)

Changes:
- New `skills/kanban/SKILL.md` with board format, complexity triggers, and card actions.
- `/todo` gains an optional `Board:` reference, a `board` action, and a complexity check on new tasks.
- `/work` proposes `/kanban` when its plan is large enough, before falling back to `/todo`.
- Installer, command index, README, framework docs, plugin metadata, and skill counts include `/kanban`.

Does NOT change:
- `/todo` remains the cross-session parent task and focus list.
- The built-in `TodoWrite` behavior.
- Small tasks keep using `/todo` or neither; no board is created silently.
- No HTML board, no renderer, no new runtime dependency.

## Success criteria (Q4)

- A complex task triggers a one-time proposal to create a board; a small task does not.
- Accepting the proposal creates `.claude/kanban/<slug>.md` with four fixed columns and self-contained cards.
- The parent `/todo` task can be linked to the board without copying the card list or its statuses.
- Card moves preserve IDs, update the board timestamp, and respect dependencies.
- `bin/validate-commands.sh` passes and the installer installs `/kanban`.

## Failure modes (Q5)

- The agent proposes a board for every task, adding ceremony. Mitigated by explicit complexity criteria and a "do not propose" list.
- Board and todo drift because statuses are duplicated. Mitigated by one source of truth per level: cards in the board, focus and coarse milestones in the todo.
- A card is marked done without evidence. Mitigated by requiring `Done when` and, when available, a `Verify` command.
- The board is created in a team repo and appears in `git status`. Mitigated by the same team-owned-repo rule used by `/onboard`, with `.git/info/exclude` for local boards.
