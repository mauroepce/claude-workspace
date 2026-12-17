---
name: adopt
description: Adopt claude-workspace capabilities selectively into an existing workspace. Inspects the repo or multi-repo workspace, recommends which skills fit (todo, kanban, workspace onboarding, review gates, ...), flags conflicts with what is already installed, and installs only the chosen subset after confirmation. Use to try the toolkit without installing every skill, or to tailor it to a workspace that already has its own commands.
---

# /adopt — Selective capability adoption

You are Claude. The toolkit should fit the user's workspace, not the other way around. Analyze first, recommend second, install only what they choose, and never install silently.

**Argument (optional):** `$ARGUMENTS` may be a path to the target workspace. Default: current directory. If it is `list`, print the catalog and stop.

## Phase 0 — Check how the toolkit is installed

The toolkit has two distribution paths, and they must not be mixed: installing both gives every skill twice.

```bash
# Plugin install: skills are namespaced and live under the plugin cache.
grep -Rqs --include='*.json' 'claude-workspace' ~/.claude/plugins 2>/dev/null && echo "plugin: present"
grep -qs 'claude-workspace@' ~/.claude/settings.json 2>/dev/null && echo "plugin: enabled"

# Curl install: user-level skill folders.
ls ~/.claude/skills/*/SKILL.md 2>/dev/null | wc -l
```

If the plugin is present, stop and say:

> "The plugin already provides every skill as `/claude-workspace:<name>`. Installing the curl set on top would duplicate them. `/adopt` is the selective path for the curl installer. If you want, I can still analyze which capabilities fit this workspace so you know what to use."

Then either do the analysis without installing (if the user wants) or stop. Never run the installer in plugin mode.

If `/adopt` runs but its catalog is missing (partial install), ask the user to re-run:

```bash
curl -fsSL https://raw.githubusercontent.com/mauroepce/claude-workspace/main/bin/install-personal.sh \
  | bash -s -- --only adopt
```

## Phase 1 — Read the catalog

Read `capabilities.tsv` next to this file. In a normal curl install it is `~/.claude/skills/adopt/capabilities.tsv`; in the source repo it is `skills/adopt/capabilities.tsv`. Columns: `id`, `group`, `requires`, `summary`. The `requires` column lists hard dependencies; resolve them when the user selects a subset.

If the file is missing, fetch it from the same branch:

```bash
curl -fsSL https://raw.githubusercontent.com/mauroepce/claude-workspace/main/skills/adopt/capabilities.tsv
```

Do not invent capabilities that are not in the catalog.

## Phase 2 — Inspect the target (read-only)

Resolve the target path from `$ARGUMENTS`; default to the current directory. Change nothing in this phase.

```bash
TARGET="<resolved path>"
cd "$TARGET" || exit 1

# Terrain: single repo, workspace, or plain folder?
test -e .git && echo "repo: yes" || echo "repo: no"
find . -maxdepth 4 \
  \( -name node_modules -o -name .venv -o -name vendor -o -name dist -o -name build -o -name target \) -prune -o \
  -name .git \( -type d -o -type f \) -print 2>/dev/null | head -30

# Existing Claude setup, user and project level
ls ~/.claude/skills/*/SKILL.md 2>/dev/null
ls .claude/skills/*/SKILL.md .claude/commands/*.md .claude/agents/*.md 2>/dev/null

# Team-owned tooling? Then project artifacts are personal, not team deliverables.
git ls-files .claude CLAUDE.md 2>/dev/null | head -5

# Memory already in place
for f in INDEX.md STATUS.md DECISIONS.md .claude/todos.md .claude/todos.local.md .claude/decisions-log.md; do
  [ -e "$f" ] && echo "found: $f"
done
ls .claude/kanban/*.md .claude/specs/*.md 2>/dev/null | head

# Tooling the capabilities depend on
for c in jq gh git; do command -v "$c" >/dev/null && echo "$c: yes" || echo "$c: no"; done

# Stack (for /scaffold relevance) and remote (for /issue relevance)
ls package.json pyproject.toml go.mod Cargo.toml 2>/dev/null
git remote get-url origin 2>/dev/null
```

Interpretation:

- **2+ repo roots below the target** -> workspace signals. Recommend `/onboard` (workspace mode) and `/add-repo` if repos get added. Do not recommend `/add-repo` for a single repo.
- **Tracked `.claude/` or `CLAUDE.md`** -> team-owned. Personal artifacts use `*.local.md`; never write into the committed `.claude/`.
- **Same-name skill already present** (user or project) -> conflict. Keep theirs. The project version wins over the user version in Claude Code, so a user-level install is shadowed anyway.
- **`jq` missing** -> the commit gate cannot run. Still offer `/code-review`, `/safe-commit`, `/safe-push`, but say the hook is unavailable until `jq` is installed.
- **No GitHub remote or no `gh`** -> `/issue` does not fit.
- **Non-TS/JS stack** -> the `/scaffold` templates do not fit; skip.
- **Existing `todos.md`, `INDEX.md`, `kanban/`** -> the memory layer is partly there. Recommend only the missing piece and say the installer never touches those files.
- **A single small repo with no cross-session work** -> `/todo` is optional; `/kanban` is skip.

## Phase 3 — Build the plan

Use the catalog plus the evidence. Recommendations are signal-based, not a checklist:

| Signal | Recommend |
|---|---|
| Software work with Claude | `work`, `quick-work`, `code-review` |
| Work spans sessions or has dependencies | `todo`; add `kanban` only with 2+ complexity signals (5+ cards, dependencies, multiple repos, multiple sessions) |
| 2+ repos or unfamiliar client repos | `onboard` (pulls its three scans); `add-repo` only if repos get added |
| Commits with Claude | `safe-commit` / `safe-push` (pull `code-review`); offer the commit-gate hook |
| Decisions worth remembering | `decision` |
| GitHub issues and `gh` present | `issue` (pulls `work`) |
| PRs/MRs reviewed by teammates; a ticket tracker or decisions log exists | `pr-feedback` |
| Hard bugs | `debug` |
| TS/JS stack | `scaffold` |
| Interviews, tests, live coding | `isolate` |

Rules:

- Be conservative. A capability with no signal is `skip`, with the reason in one line.
- Do not recommend `kanban` just because it exists; it is the most ceremony-heavy skill.
- Do not recommend `scaffold` for a stack its templates do not cover.
- `commands` is useful once 3+ skills are installed; `adopt` is already installed (it is running).
- An id that is already installed is `installed`. If it is also a dependency of a selected capability, the installer still resolves it, so label it `installed (refreshed with backup)` instead of implying a no-op. The refresh is safe but visible.
- If the user already has an equivalent skill, mode is `keep yours`; explain the conflict. Never auto-merge or rename in v1. Renaming breaks cross-skill references (`/kanban` -> `/todo`, `/work` -> `/todo`).
- Resolve `requires` transitively and show the **full install set**, including dependencies the user did not name. The installer resolves them too, but the plan must be honest about what will land.
- Collisions apply to the full set, not just the named capabilities. If a dependency (`/work` behind `/issue`, `/todo` behind `/kanban`, `/code-review` behind `/safe-commit`) already exists as a skill, do not install it silently:
  - `keep yours` -> drop the dependent too and mark it `skip (needs <id>)`, with the reason.
  - `replace (backup)` -> only with explicit consent; the installer moves the existing file to `*.bak` (or the next free `*.bak.N`) before writing the toolkit version.
  Never default to replacing a skill the person wrote.

Output:

```
ADOPTION PLAN — <path>

Context:
  · <3-6 bullets with the evidence that matters>

| Capability | Why it fits | Mode |
|---|---|---|
| /todo | ... | install |
| /kanban | ... | skip |
...

Install set (resolved): <id, dep, dep, ...>
Kept: <id> — <dependent dropped because it needs this id>
Install all recommended, choose by number, or cancel?
```

Modes: `install`, `installed (no-op)`, `installed (refreshed with backup)`, `replace (backup)`, `keep yours`, `skip`, `skip (needs <id>)`.

## Phase 4 — Apply

Before running anything, show the exact command and the **resolved** id list (including dependencies). Say which existing files it will replace. Install only after an explicit yes.

```bash
curl -fsSL https://raw.githubusercontent.com/mauroepce/claude-workspace/main/bin/install-personal.sh \
  | bash -s -- --only id1,id2,...
```

What the installer guarantees:

- It installs every resolved id, including dependencies that were not named in `--only`.
- It backs up every replaced file before writing: `*.bak`, or the next free `*.bak.N` when that backup already exists. Nothing is silently lost, and files whose content is unchanged are skipped.
- It records the run in `~/.claude/adopted.tsv` (timestamp, source URL, requested ids, resolved ids) only when every download succeeds.
- It removes legacy command files only for the selected ids.
- It does not touch the target repo and does not merge or rename skills. If a dependency exists and the user chose `keep yours`, do not pass the dependent id.

If the selection includes `safe-commit` or `safe-push`, offer the hooks next and explain exactly what they do:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/mauroepce/claude-workspace/main/bin/install-hooks.sh)
```

The hooks need `jq`, modify `~/.claude/settings.json`, back it up with a timestamp, and add the commit gate plus session status. Run them only with explicit consent. If `jq` is missing, do not claim the gate is active.

Do not offer `isolate`, `add-repo` or `kanban` as part of the install if the plan marked them skip. Do not add an already-installed id to `--only` unless the user wants to refresh it; dependencies resolved by the installer may still be refreshed with a backup.

## Phase 5 — Verify and hand off

- Check each installed skill: `~/.claude/skills/<id>/SKILL.md` exists and starts with `---`.
- Read the last manifest row: `tail -1 ~/.claude/adopted.tsv`.
- Report: installed, skipped and why, hook state, and what to run next.
- Next steps, only when installed:
  - `/commands` — see the whole toolkit.
  - `/onboard` — map an unfamiliar repo or workspace. This is separate from adoption.
  - `/todo` — open the first task.
- If `/onboard` is not installed, offer `--only onboard` instead of telling the user to run it.

## Re-runs and updates (v1 boundary)

If `~/.claude/adopted.tsv` exists, show the last adoption before planning. Mark already-installed skills as `installed` and do not add them to the requested list; dependencies the installer resolves may still be refreshed with a backup, so say so. Re-running the installer backs up customized files (`*.bak`, then `*.bak.N`) before replacing them. v1 has no `status`, `update` or `prune` action; say that plainly instead of inventing one.

## What NOT to do

- Don't install before the plan is shown and confirmed.
- Don't overwrite, merge or rename a same-name skill. Keep theirs; offer a manual diff if asked.
- Don't install a dependent whose required skill the user chose to keep. Drop the dependent and explain.
- Don't recommend the full catalog. A short, justified plan is the point.
- Don't claim the commit gate works without `jq` and the hooks.
- Don't write into the target's committed `.claude/`; this command installs user-level skills.
- Don't mix plugin and curl installs. If the plugin is present, stop and explain.
- Don't invent `status` / `update` / `prune`; v1 does not have them.
