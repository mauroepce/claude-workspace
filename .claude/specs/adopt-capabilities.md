# Spec: /adopt selective capability adoption

Date: 2026-12-13
Status: implemented — pending commit

## Verification (2026-12-13)

- `bin/validate-commands.sh`: 20 skills checked, 0 errors, 0 warnings (both behavior suites pass).
- `bash -n bin/install-personal.sh` and `bash -n bin/validate-commands.sh`: syntax OK.
- `git diff --check`: no whitespace errors.
- Smoke tests in temporary homes against `file://`:
  - `--list` prints the grouped catalog without installing.
  - `--only kanban` installs `/kanban` + `/todo`; `--only onboard` pulls conventions, architecture and journeys; `--only safe-commit` pulls `/code-review` + the code-reviewer agent and prints the hooks note.
  - `--only adopt` installs `SKILL.md` + `capabilities.tsv`; `--only nope` is rejected.
  - Full install (no flags) still installs 20 skills, templates and agent, and writes no manifest (the manifest is for selective adoptions).
  - Re-running `--only adopt` backs up both files as `*.bak`, then `*.bak.1`, and records the source URL in one manifest row per successful run.
  - The validator rejects a catalog row with the wrong field count, an empty group/summary, a self-dependency, and a catalog/`PERSONAL_SKILLS` mismatch (tested on a throwaway copy; exit 1).

## Why now (Q2)

The toolkit installs all or nothing: the plugin brings every skill, and the curl installer installs all 19. Someone who wants one capability — the workspace layer, `/todo` + `/kanban`, the review gates — has to take the whole set, and nothing inspects their existing workspace to say what fits or what conflicts. The missing layer is adoption: analyze the target, recommend the subset, and integrate it without overwriting what the person already has.

## Changes / does NOT change (Q3)

Changes:

- New `skills/adopt/SKILL.md` and `skills/adopt/capabilities.tsv` (one catalog: id, group, requires, summary).
- `bin/install-personal.sh` gains `--list` and `--only <ids>`: transitive dependency resolution, per-selection legacy cleanup, conditional templates/agent install, a manifest at `~/.claude/adopted.tsv` for selective installs, and the catalog installed next to `/adopt`.
- `bin/validate-commands.sh` cross-checks the catalog against `skills/` and the installer array.
- `/commands` lists `/adopt`; `/onboard` points to it when installed; README gets a third install option; FRAMEWORK gets the skill entry; plugin metadata and counts move to 20 skills / v2.6.0.
- Decision logged in `.claude/decisions-log.md`.

Does NOT change:

- `/onboard` does not install anything. It stays codebase understanding.
- The default install is unchanged: no flags = all skills.
- Skills stay user-level; v1 does not install into a project `.claude/`.
- No auto-merge or rename of a same-named skill, and no `status` / `update` / `prune`.
- No new runtime dependency: the catalog is TSV, so the installer needs no `jq`.

## Success criteria (Q4)

- `install-personal.sh --list` prints the grouped catalog with ids, summaries, dependencies and installed markers, without writing anything.
- `--only kanban` installs `/kanban` and `/todo` (hard dependency) and nothing else; `--only onboard` pulls conventions, architecture and journeys.
- `--only adopt` installs `SKILL.md` + `capabilities.tsv`, so `/adopt` works with no other skill installed.
- The installer backs up replaced files, writes one manifest row, and prints a hooks note for `safe-commit` / `safe-push`.
- `/adopt` inspects single-repo, workspace and team-owned layouts, detects same-name skills and missing `jq`/`gh`, presents a justified plan, and never installs before confirmation.
- Existing same-name skills are kept, not overwritten or renamed.
- `bin/validate-commands.sh` passes with 20 skills and the catalog cross-checks.

## Failure modes (Q5)

- Recommending everything and recreating the all-or-nothing install. Mitigated by signal-based relevance rules and a short, justified plan.
- Auto-merging or renaming a colliding skill and breaking cross-references (`/work` -> `/todo`, `/kanban` -> `/todo`). Mitigated by "keep yours / manual merge" only.
- Installing the commit-gate skills without the hook and claiming protection. Mitigated by an explicit hooks step and a `jq` check.
- Drift between the catalog, the installer array and the docs. Mitigated by the validator cross-checks and one catalog source.
- Reaching into a team's committed `.claude/`. Mitigated by user-level installs and the `*.local.md` rule for personal artifacts.
- Reinstalling over customized skills. Mitigated by `*.bak` backups and the manifest; `status` / `update` are explicitly out of scope for v1.
