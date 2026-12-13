---
name: todo
description: Manage persistent todos/milestones for current work. Unlike Claude Code's built-in TodoWrite (which is session-only), these survive across sessions in .claude/todos.md. Create tasks with milestones, mark them done, see current focus. Complex tasks may link a /kanban board. Use when a task is big enough to span multiple sessions, or when you need to remember "where was I?". Also activate on in-prose markers — "TODO:", "blocker:", "done:", "checkpoint" — which map to explicit todo-file operations.
---

# /todo — Persistent task tracking with milestones

You are Claude. The user wants to manage tasks (with multiple milestones each) that survive across Claude Code sessions.

This complements — does NOT replace — the built-in `TodoWrite` tool. Use TodoWrite for in-session tracking (the in-the-moment task list you maintain while working). Use `/todo` to PERSIST those todos to a file so they survive when the session ends.

`/kanban` is the decomposition layer for complex work: the board holds the executable cards (Backlog → In progress → Blocked → Done), while `/todo` holds the parent task, the focus, and a few coarse milestones. A todo task links to its board with a `Board:` metadata line. Never copy the card list or card status into the todo file.

If the optional session-status hook is installed (`bin/install-hooks.sh`), the focused task and its next milestone are pushed into context automatically at session start — `/todo list` remains the on-demand view.

**Argument (optional):** `$ARGUMENTS` may be an action keyword. If empty, show the menu.

## Phase 1 — Read current state

First, always load the existing todos file (or create if missing):

```bash
# Check for existing todos file
test -f .claude/todos.md && echo "found .claude/todos.md"
test -f .claude/todos.local.md && echo "found .claude/todos.local.md"
test -f TODOS.md && echo "found TODOS.md"
```

If none exists yet, the user is creating their first task. Skip to "Action: new" below.

If one exists, read it fully so you have context on all active tasks before doing anything. If the focused task has a `Board:` line, note the path; read the board when the user asks for execution detail or when you need the next card. Do not load every board at session start.

**Workspace roots:** if the current directory is not a git repo but 2+ git repos live below it, at any depth (a parent folder holding multiple projects, flat or grouped as `repos/<domain>/<repo>/`), the todos file lives HERE — at the workspace root — so one file tracks work across all the repos. Tag each task with the repo it belongs to (see the format below). Everything else works the same.

## Phase 2 — Determine intent

Parse `$ARGUMENTS` to determine action:

| Argument starts with | Action |
|---|---|
| `new`, `add`, `create` | Create a new task with milestones |
| `done`, `complete`, `check` | Mark a milestone as completed |
| `list`, `status`, `show`, empty | Show current state of all tasks |
| `focus`, `switch` | Switch active task (when multiple are in-progress) |
| `board`, `kanban` | Attach or create a `/kanban` board for the focused task |
| `archive`, `clean` | Move fully-completed tasks to archive section |
| `delete`, `remove`, `cancel` | Remove a task entirely (rare — usually archive is better) |

If `$ARGUMENTS` doesn't match clearly, ask:

> "What do you want to do?
> 1. **new** — create a new task with milestones
> 2. **done <N>** — mark milestone N done on focused task
> 3. **list** — show all current tasks and their progress
> 4. **focus <task>** — switch which task is the focused one
> 5. **board** — attach or create a `/kanban` board for the focused task
> 6. **archive** — move fully-completed tasks to archive
>
> Or just describe what you need."

## Action: new

Ask the user, one at a time:

### Q1 — Task title (one line)

> "What's the task in one line? (e.g., 'Build user dashboard with charts')"

Save as the task title. Generate a kebab-case slug for internal use.

### Q2 — Break into milestones

> "How do you want to break this into milestones? Two options:
> 1. **I tell you the milestones** (you list them, comma-separated or one per line)
> 2. **You propose milestones** (I'll suggest 3-7 based on the task description; you accept or revise)
>
> Which?"

If user picks option 1: capture the list.
If user picks option 2: propose 3-7 concrete milestones based on the task. Each should be:
- Specific (verb + object: "Define API contract" not "Plan API")
- Actionable (someone could start working on it without further definition)
- Verifiable (you can tell when it's done)
- Independent enough to ship/test in isolation (when possible)

Example for "Build user dashboard with charts":
1. Spec the dashboard data model (what charts, what data sources, what filters)
2. Build API endpoint(s) for chart data
3. Add Recharts dependency and base layout
4. Implement the 3 chart components
5. Wire filtering UI to API
6. Add empty/loading/error states
7. Write tests for API and 1 representative chart

If the task shows **two or more** complexity signals — 5+ executable cards, dependencies, multiple repos, or multiple sessions — say so before moving on:

> "This task is large enough that a flat milestone list will hide dependencies. Want me to create a `/kanban` board for the execution cards? This todo task stays the parent and links to it."

A single signal is not enough: a five-step task in one repo with no dependencies stays a plain todo. If the user accepts, finish saving this task, then run `/kanban new` with this title, milestones, and the saved task slug as context. Keep the parent task at 2–4 coarse milestones; the detailed steps live on the board. `/kanban` owns writing the link on both sides; do not add it here. If the user declines, continue with the flat milestones and do not ask again in this session. The decision is session-scoped; `/todo board` is the explicit way to revisit it later. If `/kanban new` is aborted before writing, leave the saved todo unchanged and without a `Board:` line.

### Q3 — Estimated effort (optional)

> "Total estimated effort? (Optional. Helps calibrate later. e.g., 'half a day', '2 sessions', '1 week')"

If user skips, that's fine. Skip it.

### Q4 — Active status

> "Is this the focused task right now (the one you're actively working on)? Y/n"

Default Y. If Y, mark this task as `[FOCUSED]` and unmark any other previously focused task.

### Save the new task

Append to `.claude/todos.md` (default), or write the file if it doesn't exist. Format:

In a workspace root, extend the metadata line with the repo tag: `*Started: <date> | Estimated effort: <effort> | Repo: <child-repo-dir>*`.

When `/kanban` links a board to this task, the metadata line gains `| Board: .claude/kanban/<slug>.md` at the end (the filename may end in `.local.md` for a team-owned repo). The path is relative to the directory holding this todos file — the workspace root for a workspace todo. Do **not** include a `Board:` field when no board exists — `/todo board`, `/todo list`, and `/todo archive` treat a `Board:` line as a real board.

\`\`\`markdown
## <task-slug> — <Task title> [FOCUSED]

*Started: <YYYY-MM-DD> | Estimated effort: <effort or "TBD">*

### Milestones

- [ ] 1. <Milestone 1>
- [ ] 2. <Milestone 2>
- [ ] 3. <Milestone 3>
...

### Notes

*(empty — populated as work progresses, with decisions made, blockers hit, etc.)*

---
\`\`\`

If the file is empty, first add a header:

\`\`\`markdown
# Tasks

Personal task tracking. Each task has milestones, optional notes, and a focus marker.

\[FOCUSED\] marks the active task (only one at a time, by convention).

When tasks are fully done, run \`/todo archive\` to move them to the Archive section.

---

\`\`\`

After saving, output:

> "Task created: '<title>'. <N> milestones. <Path> updated.
>
> When you make progress, run `/todo done <N>` to mark milestones complete.
> When the session ends and you return tomorrow, run `/todo list` to remember where you were."

## Action: done <N>

Identify the focused task from the file (the one marked `[FOCUSED]`).

Update milestone N from `- [ ]` to `- [x]` and append `(done: <today's date>)` after the milestone text.

Check if ALL milestones are now done:
- If yes, ask: "Task '<title>' is now fully complete. Run `/todo archive` to move it to the archive section?"
- If no, output: "Marked milestone <N> done. <X>/<Y> milestones complete on '<title>'."

If `$ARGUMENTS` doesn't include a number, ask: *"Which milestone? (number from the focused task)"*. Show the current focused task's milestones so the user can pick.

## Action: list

Read the file. Output a clean summary:

```
ACTIVE TASKS

[FOCUSED] honorarios-prep — Study honorarios-cl for Carvuk interview
  Progress: 3/5 milestones complete (60%)
  Started 2026-06-18, focused since 2026-06-19
  Latest milestone done: "Read 5 critical files" (2026-06-19)
  Board: .claude/kanban/honorarios-prep.md (next: K-4)
  Next: Fill decisions-log.md

other-task — Build user dashboard with charts
  Progress: 1/7 milestones (14%)
  Started 2026-06-15

ARCHIVE (5 tasks, last archived 2026-06-10)
```

If notes exist for the focused task, append:

```
Notes on focused task:
- <recent note 1>
- <recent note 2>
```

## Action: focus <task>

Find the task whose slug matches `$ARGUMENTS` (after "focus "). Mark it `[FOCUSED]`, remove the marker from any other task.

Output:
> "Focused task is now '<title>'. <N>/<M> milestones complete. Next: '<first unchecked milestone>'."

## Action: board

Attach or create a `/kanban` board for the focused task.

1. Read the focused task's metadata. If it already has a `Board:` path, show the path and the board's next card. Do not create a second board. If the file is missing, warn and offer to recreate it or unlink the stale reference.
2. If it has no board, ask:
   > "The focused task has no board. Want me to create one with `/kanban`? The todo task stays the parent, and the board holds the execution cards."
3. If the user accepts, invoke `/kanban new` with the task title, current milestones, and this task's slug as context. `/kanban new` writes the link on both sides (`Board:` here, `Todo:` in the board header); do not write it twice.
4. Do not copy the card list into the todo file. The milestones remain coarse; the board carries the fine-grained work.

## Action: archive

Find all tasks where 100% of milestones are checked. If a task has a `Board:` line, read the board first: warn when cards remain outside Done and ask before archiving. If the board file is missing, warn about the stale link. Move the task to the Archive section (create if missing). Add archive date.

Output:
> "Archived <N> completed tasks. <M> still active."

## Action: delete (rare)

If the task has a `Board:` line, read the board first and warn before the standard confirmation:

> "This task is linked to `<board-path>`. Deleting the todo leaves the board without a parent. Archive the board too, unlink and keep it active, or cancel?"

- **Cancel** → stop.
- **Archive the board too** → run `/kanban archive` for that board, then delete the task.
- **Unlink and keep the board** → remove `Todo:` from the board header, update the board's `Updated:`, then delete the task (the board keeps its current status).

Never delete a linked task without one of those three choices. With no board, confirm the standard way:

> "Delete '<title>' completely? Usually you want `archive` instead — that preserves history. Confirm with 'yes delete' or cancel."

If confirmed, remove from file entirely.

## Adding notes to a task

If during the conversation the user articulates a decision, blocker, or learning relevant to the focused task, ask:

> "Want me to add a note to the focused task?
>   Note: <quote the user's words>"

If yes, append to the "Notes" section of that task with today's date.

Notes are gold for the "where was I?" moment after a long break.

## In-prose markers (push vocabulary)

The user can drive the todos file without invoking `/todo` explicitly, by writing markers mid-conversation. These are EXPLICIT instructions — honor them when noticed, no extra confirmation needed:

| Marker | Operation |
|---|---|
| `TODO: <text>` | Append as a new unchecked milestone on the focused task (or as a standalone task if none is focused) |
| `blocker: <text>` | Append to the focused task's Notes with today's date, prefixed `Blocker:` |
| `done: <text>` | Mark the milestone matching `<text>` as done. If no milestone matches unambiguously, ask which one |
| `checkpoint` | Flush now: reconcile the current in-session TodoWrite state into the todos file |

Two rules keep this safe:
- A marker is a line the user WROTE, not a topic they mentioned. "we should handle the blocker eventually" is conversation; `blocker: pg18 won't boot with the compose volume` is an instruction.
- `done:` requires an unambiguous match against an existing milestone. When in doubt, ask — never guess-complete.

"No extra confirmation" means don't ask BEFORE applying; it doesn't suspend transparency. Apply the marker, then show the resulting change in one line (e.g., "todos.md: milestone 4 marked done"). This is the marker-flow exception to "don't write the file without showing the user what's being saved" below — the marker itself was the user showing you.

## Composition with `/work`

When `/work` is invoked and produces a plan in Phase 3, choose the tracker by complexity:

- **Two or more complexity signals** (5+ steps, dependencies, multiple repos, multiple sessions): suggest `/kanban` first.
  > "This plan has <N> dependent steps across <M> sessions/repos. Want me to split it into a `/kanban` board? The parent task stays in `/todo` with a few coarse milestones."
- **3+ steps with fewer than two complexity signals** (typically one repo, one session, no dependencies): suggest persisting them as a `/todo` task.
  > "This plan has <N> steps. Want to persist it as a `/todo` task so it survives the session?"

If the user accepts a board, run `/kanban new` with the spec and plan as context. `/kanban` owns creating or linking the parent todo task and writing both sides of the link; do not create a second parent task here. If the user declines the board, fall back to the `/todo` suggestion once when there are 3+ steps.

This is the bridge: `/work` for the structured spec, `/kanban` for the execution cards, `/todo` for the persistent focus.

## What NOT to do

- Don't auto-mark milestones as done just because the user mentions them in passing. Wait for explicit `/todo done <N>` or an explicit `done: <text>` marker.
- Don't copy a linked board's cards into milestones or mirror card status in the todo file.
- Don't delete a todo task whose board is still active without warning and choosing archive, unlink, or cancel.
- Don't archive a task whose linked board still has cards outside Done without warning the user first.
- Don't write the file without showing the user what's being saved.
- Don't replace Claude Code's built-in TodoWrite. They serve different scopes (TodoWrite = in-session, `/todo` = cross-session).
- Don't keep all archived tasks forever. Suggest cleanup periodically: *"Archive section has 50 tasks. Trim to last 10?"*
- Don't add `Co-Authored-By: Claude` to the file.
