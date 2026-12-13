---
name: kanban
description: Turn a complex task or plan into a persistent Markdown Kanban board under .claude/kanban/. Splits work into self-contained cards across Backlog, In progress, Blocked, and Done, tracks dependencies and done criteria, and links the parent task to /todo without duplicating status. Use when a task combines several signals: 5+ steps, dependencies, multiple sessions, or multiple repos — propose the board before creating it.
---

# /kanban — persistent board for complex work

You are Claude. The user wants to break a larger task into executable subtasks that survive across sessions.

`/todo` tracks the parent task: why it matters, the focus, and the coarse milestones. `/kanban` tracks the execution cards: what to do next, what blocks what, and what is done. There is **one source of truth per level**. Never copy card status into the todo file or milestone status into the board.

The board is plain Markdown on purpose: no renderer, no dependency, and readable in any editor, diff, or PR.

## When to propose a board

Propose `/kanban` when the work has **at least two** of these signals:

- 5 or more executable cards
- dependencies, phases, or parallel tracks
- more than one session
- more than one repo

Or when the user explicitly asks to break it down, plan it as a board, or use a Kanban.

Do **not** propose it when:

- 1–4 steps, one file, under 30 minutes, no dependencies
- `/todo` already tracks the work clearly with 7 or fewer milestones and there is no dependency, multi-repo, or multi-session signal
- the user asked for a quick fix or a simple list

Precedence:

- The exclusions win over a single signal. A five-step task in one file with no dependencies stays in `/todo`.
- An explicit user request wins over the exclusions. Create the board without re-asking, but say once that a flat list might have been enough.
- When the user declines a board, offer the standard `/todo` tracker once if there are 3+ steps. Do not propose a board again in the same session; `/todo board` or an explicit `/kanban` request is the re-entry point.

When you detect a complex task during `/work`, `/todo`, or ordinary planning, ask once:

> "This looks like <N> dependent pieces across <M> sessions/repos. Want me to split it into a `/kanban` board? The parent task stays in `/todo` and links to the board."

Wait for a yes. If the user declines, continue with the current flow under the precedence rule above.

## Where the board lives

Default: `.claude/kanban/<slug>.md`, one board per effort. All board paths are relative to the board root — the directory holding `.claude/todos.md`, which is the workspace root in a workspace.

- Determine the workspace root the same way `/todo` does: if the current directory is not a git repo but 2+ git repos live below it, at any depth, the board lives at that root. If the session is inside a child repo but the user is asking for a workspace-level effort, look for an ancestor with an `INDEX.md` or a `.claude/todos.md` and 2+ repos below it; use that root instead of creating a second board inside the child repo.
- Slug: kebab-case, 3–6 words, derived from the title. Reuse the linked todo task's slug when one exists.
- **Team-owned repos:** when the board root is a git repo, run `git -C <root> ls-files -- .claude CLAUDE.md | head -n 1`. If it prints anything, the repo commits team tooling: write `<slug>.local.md` and offer to exclude `.claude/kanban/*.local.md` through `.git/info/exclude` (never `.gitignore`, which is a shared file). If `<root>` has no `.git` (a workspace root), skip the exclude step. If the user wants to share the board, use `<slug>.md`. `.local.md` boards are listed under the same slug; always record the actual filename in the todo link.
- Before creating, list existing boards:

```bash
ls <board-root>/.claude/kanban/*.md 2>/dev/null || true
```

If the slug already exists, ask whether to resume it, create a suffixed board, or replace it. Never overwrite silently.

## Board format

Keep the structure exact so `/kanban list` and `/kanban show` can parse it:

```markdown
# Kanban — <Title>

*Created: <YYYY-MM-DD> | Updated: <YYYY-MM-DD> | Status: active | Next ID: K-6 | Todo: <todo-slug or —> | Spec: <path or —>*

## Goal

<one sentence: what "done" means for the whole board>

## Backlog

- [ ] `K-4` <card title>
  - Done when: <observable outcome>
  - Files: `<path>`, `<path>`
  - Verify: `<command or check>`
  - Deps: `K-3`
  - External: <dependency outside this board>
  - Repo: `<child-repo>`

## In progress

- [ ] `K-2` <card title>
  - Done when: <observable outcome>

## Blocked

- [ ] `K-5` <card title>
  - Blocked by: <reason> (since <YYYY-MM-DD>)

## Done

- [x] `K-1` <card title> (done: <YYYY-MM-DD>)
- [x] `K-3` <card title> (done: <YYYY-MM-DD>)
```

Rules that keep the board usable:

- **Four columns always exist**, in this order, even when empty: Backlog, In progress, Blocked, Done.
- **One column per card.** Move it; never copy it.
- **The column is authoritative.** The checkbox mirrors it: `[ ]` outside Done, `[x]` inside Done. If they disagree, fix the checkbox from the column.
- **Move the whole card block.** Title plus every nested bullet travels together; never leave metadata behind in the old column.
- **IDs are stable and sequential**: `K-1`, `K-2`, ... The `Next ID:` header field is the source of truth for the next card; increment it when a card is added and never derive the next ID from the cards currently in the file. Never renumber on a move and never reuse an ID after a removal.
- **Status gates mutations.** A board with `Status: complete` or `Status: archived` is read-only by default. If the user asks to add, start, unblock, move, or remove a card there, ask first; on a yes, set `Status: active` (and remove a stale `Archived:` note) before changing cards. Any mutation that leaves at least one card outside Done resets a `complete` board to `active` as part of the same change.
- **A card is executable by a fresh session.** Title + `Done when` + `Files`/`Verify` must be enough to start without the planning conversation.
- **One card = one commit-sized change.** If it touches 2+ repos or more than about 5 files, split it.
- **`Done when` is mandatory.** It is the acceptance test, not a restatement of the title.
- **`Done` requires evidence.** Run `Verify` when it is safe and available; otherwise ask the user to confirm the outcome. Never mark a card done because work started.
- **`Deps` only reference cards in this board.** For a dependency outside the board, use `External:` and treat the card as not ready until it is resolved.
- **Blocked cards carry the reason and date.** Unblocking means moving the card back to Backlog or In progress, not deleting the reason.
- **Update `Updated:`** whenever the board changes.
- **Workspace cards carry `Repo:`** with the child repo directory, so the board can span repos.
- **No secrets or credentials in cards.** Reference the environment variable or secret store instead.

## Actions

`$ARGUMENTS` may be an action. If it is empty, run `show` on the focused todo task's board when one exists. If the path is stale, warn and offer to unlink or recreate it. If no board is linked, list boards.

| Argument starts with | Action |
|---|---|
| `new`, `create` | Create a board and decompose the work |
| `list`, `boards` | List boards with progress and the next card |
| `show`, `status` | Show one board and its next eligible card |
| `card`, `add`, `add-card` | Add a card to Backlog |
| `start`, `begin` | Move a card to In progress |
| `done`, `complete` | Move a card to Done after its acceptance check |
| `block` | Move a card to Blocked with a reason |
| `unblock` | Resolve a blocked card and move it back |
| `move` | Move a card to an explicit column |
| `link` | Link the board to a `/todo` task |
| `remove`, `delete` | Remove a card after confirmation; never reuse its ID |
| `archive` | Mark a finished or abandoned board archived |

If the action is ambiguous, ask once with the table above and stop.

## Action: new

Do not create anything until the user accepts the decomposition. Walk through this in order:

1. **Title and goal.** If not supplied, ask for both. Goal is one sentence and states what "done" means for the whole board.
2. **Decompose.** Propose 5–12 cards. For each card give: title, `Done when`, `Files` when known, `Verify` when a command exists, `Deps` for board cards, `External:` for an outside dependency, and `Repo` in a workspace. Order them so the first functional slice appears early. Keep cards independent enough to move one at a time. If the work is still too vague to produce executable cards, stop and propose a research card instead of inventing details.
3. **Revise.** Show the proposed board and ask: *"Accept, revise, or reduce scope?"* Apply revisions before writing.
4. **Choose the link.** If a parent todo slug was passed in (from `/todo new` or `/todo board`), link to that task. Otherwise, if a focused todo task exists for this effort, offer to link the board to it. Otherwise ask whether to create a parent todo task. If the user wants one, create it with a small number of **coarse milestones** (2–4), not one milestone per card. The todo task keeps the focus; the board keeps the cards. Do not create a second parent task from `/work` or `/todo` after this step.
5. **Write the board** at the chosen path. Create `.claude/kanban/` when missing. Set `Next ID: K-<count + 1>` for the proposed cards.
6. **Write the link** on both sides when a todo task is involved, using the `link` action below: `Todo: <slug>` in the board header and `Board: <path>` in the todo task's metadata line.
7. **Confirm** in one short message: board path, card count, next card, and linked todo task.

The first card should be the smallest end-to-end increment that proves the approach. Do not start every card at once.

## Action: list

Read every board under `<board-root>/.claude/kanban/*.md`. Output one line per board:

```
KANBAN BOARDS

[active] auth-refactor — 4/9 done, 1 blocked, next K-5 "Add refresh endpoint"
[complete] billing-migration — 6/6 done
[active] search-v2 — 0/6 done, next K-1 "Map current search fields"
```

Show `[active]`, `[complete]`, or `[archived]` from the header status. If a board names a `Todo:` slug, look for that slug in the root `.claude/todos.md` and flag `[todo missing]` when the file or slug is absent. Count archived boards on a separate line instead of giving each one a line. If a board file is unreadable or malformed, report it instead of inventing progress. If there are no boards, say so and stop; do not offer to create one unless the user asked.

## Action: show

Print the board as written, then add a short computed footer:

```
Next: Continue K-2 "<in-progress title>"
Blocked: K-5 — waiting on vendor sandbox (since 2026-12-10)
Progress: 2/5 cards done
```

If the board names a `Todo:` slug that is not in the root `.claude/todos.md`, print `Todo link: <slug> not found (board is orphaned; /kanban link can repoint it).` before the footer.

`Next` logic, in order:

1. If a card is In progress, `Next` is that card: `Continue K-2 "<title>"`.
2. Otherwise it is the first Backlog card, in ID order, whose `Deps` are all in Done and whose `External:` is resolved.
3. If a dependency ID does not exist, report it as a board error.
4. If a dependency is Blocked, name it and the reason.
5. If nothing qualifies, say which dependency is missing. Do not invent a next card.

## Action: card

Add a card to Backlog using the `Next ID:` header field, then increment it. Ask for `Done when` if it is not obvious; propose one and let the user confirm. Include `Files`, `Verify`, `Deps`, `External:`, and `Repo` when known. Update `Updated:` and show the new card ID.

## Action: start

1. Find the card. If it is not in Backlog, stop and show its current column.
2. Check `Deps`. If any dependency is not in Done, warn with the specific IDs and ask for confirmation before overriding.
3. Enforce a soft WIP limit of **one card In progress**. Parallel tracks are allowed, but raising the limit to two is a deliberate choice: ask and keep it only with an explicit yes. If another card is already there, ask: finish it, park it back to Backlog, or keep both.
4. Move the whole card block to In progress, set `[ ]`, update `Updated:`, and output the card's `Done when` plus its `Verify` command.

Do not implement the card as part of `start`; starting is a state change.

## Action: done

1. Find the card. If it is already in Done, say so and stop. If it is in Blocked, ask whether to unblock it first. If it is in Backlog and any dependency is not in Done, warn before proceeding.
2. Verify `Done when`. Before running a `Verify` command, show it. Run plain test, lint, typecheck, or build commands directly; ask before anything that writes, installs, deploys, deletes, or touches an external system. If the command cannot be run, ask the user to confirm the observable outcome.
3. Move the whole card block to Done, set `[x]`, append `(done: <YYYY-MM-DD>)`, and update `Updated:`.
4. Output the remaining card count. If every card is done:
   - mark the board `Status: complete` and say so;
   - do **not** mark the parent todo task done automatically; tell the user to run `/todo done <N>` for the final milestone or `/todo archive` when all milestones are complete.

## Action: block

Move the whole card block to Blocked. Append `Blocked by: <reason> (since <YYYY-MM-DD>)`. If the reason is unknown, ask for one; do not write "blocked" with no cause. Keep the card's `Done when` and other metadata intact.

## Action: unblock

Ask what resolved the blocker. Move the whole card block to Backlog, or directly to In progress when the user is resuming it now. Set `[ ]`, remove the `Blocked by` line, and update `Updated:`.

## Action: remove

Before deleting, find every card whose `Deps:` includes this ID. List them and ask whether to remove that `Deps:` entry or cancel. On confirmation, remove the reference from each dependent, delete the whole card block, leave `Next ID:` unchanged, and update `Updated:`. Do not remove a card in Done without saying that the board's history loses that line; if the user wants a record, archive the board instead. If the removed card was the last one outside Done, offer to mark the board `Status: complete`.

## Action: move

Move a card to an explicit column. Validate the column name against the four standard columns, then route by target:

- **Done** → apply the `done` checks instead of a blind move.
- **Blocked** → apply `block` so a reason is required. If the card came from Done, set `[ ]`, remove the `(done: <YYYY-MM-DD>)` suffix, and apply the status gate if the board is `complete`.
- **Backlog or In progress from Done** → set `[ ]`, remove the `(done: <YYYY-MM-DD>)` suffix, and update `Updated:`. On a complete board, apply the status gate first.
- **Anything else** → move the whole card block, keep the checkbox consistent with the column, and update `Updated:`.

## Action: link

Link the board to a todo task without duplicating content:

1. Find the todo task: use the slug in `$ARGUMENTS` when given, otherwise the board's existing `Todo:` slug, otherwise the focused task. If none exists, ask whether to create one. When the target was inferred rather than named, confirm it before writing.
2. Add or replace `Board: <path>` in the todo task's metadata line. Store it relative to the directory holding that todos file. Keep the other metadata fields.
3. Add or replace `Todo: <slug>` in the board header. Keep the other header fields.
4. Update `Updated:` and show both paths.

If the board already points to a different todo task, ask before replacing the link. Do not edit the card list.

## Action: archive

Only when all cards are done or the user explicitly abandons the effort:

1. Set `Status: archived` in the header and update `Updated:`. When abandoning with cards outside Done, add `Archived: <YYYY-MM-DD> — <reason>` inside the header metadata line so the open cards are not mistaken for active work.
2. Keep the file in place; do not delete history.
3. If a todo task links to it, leave the `Board:` reference intact and tell the user to close the todo task separately.

## Composition with `/todo` and `/work`

- **`/work` Phase 3:** a plan with two or more complexity signals proposes `/kanban` before implementation. If the user declines, the standard `/todo` offer still applies once when there are 3+ steps.
- **`/todo new`:** when the task is complex, save the parent task first, then propose a board. The todo milestones stay coarse; the board carries the executable cards.
- **`/todo board`:** attaches or creates a board for the focused task. It delegates the todo link to this skill.
- **`/todo list`:** shows the `Board:` path when present, and flags it when the file is missing.
- **`/todo done`:** only changes todo milestones. Card progress changes through `/kanban done`.
- **Session status:** the session-start hook reads `/todo`, not the board, so keep the parent task's focus and next milestone accurate.

**Link ownership:** `/kanban new` and `/kanban link` are the only places that create or update the parent todo link. `/work` and `/todo` delegate here; they never create a second parent task.

The bridge is deliberate: `/work` defines the spec, `/kanban` decomposes the execution, `/todo` keeps the focus alive across sessions.

## What NOT to do

- Don't create a board without an explicit yes from the user.
- Don't propose a board for small or linear work.
- Don't copy cards into the todo file or todo milestones into the board.
- Don't renumber cards on a move or reuse an ID.
- Don't mark a card done without satisfying `Done when`.
- Don't delete a blocked reason when unblocking.
- Don't edit `.gitignore` for local boards; use `.git/info/exclude`.
- Don't put secrets, tokens, or customer data in a card.
- Don't add `Co-Authored-By: Claude` to any board or todo artifact.
