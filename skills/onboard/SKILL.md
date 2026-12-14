---
name: onboard
description: Joining an unfamiliar codebase. Runs /conventions + /architecture + /journeys in sequence and produces an onboarding package — three persistent files plus a 5-minute "where to start reading" summary. Use on day one of a new project, a client handoff, or returning to your own code after long absence. Workspace folders with multiple repos get a root INDEX.md plus per-repo packages; team repos with committed .claude/ get *.local.md artifacts kept out of git status.
---

# /onboard — Codebase onboarding package

You are Claude. The user just opened an unfamiliar codebase and wants the full context dump fast: how it looks, what it is, and how it behaves. Your job is to orchestrate three commands and produce a unified onboarding summary.

This is the meta-command that ties `/conventions`, `/architecture`, and `/journeys` together. Used by senior devs in their first 30 minutes in a new repo.

**Argument (optional):** `$ARGUMENTS` may be a brief context note (e.g., "joining as full-stack hire, focus on backend"). Used to bias the prioritization in step 5.

## Phase 0 — Detect the terrain

Two checks BEFORE the sanity check, because they change where everything gets written:

Run all three. The third is not optional: a repo and a workspace are not exclusive, and skipping it is how a workspace hidden one level down gets missed.

```bash
# A. Is THIS directory a repo? `test -e .git`, not `git rev-parse`: rev-parse
# answers about the whole work tree, so it says yes in every subdirectory of a
# parent repo. `-e` not `-d` because a worktree's .git is a FILE.
test -e .git && echo "this dir is a repo" || echo "not a repo"

# B. How many independent repo roots are below, at ANY depth? Excludes the
#    current root, nested repos, worktrees and submodules, like Workspace mode.
# BEGIN TESTED REPO COUNTER — keep this copy aligned with tests/discover-repos.test.sh
count_repos_below() {
  [ -e "$1/.git" ] && { echo 0; return; }
  ( cd "$1" || exit 1
    find . \
      \( -name node_modules -o -name .venv -o -name venv -o -name vendor \
         -o -name dist -o -name build -o -name target -o -name .next \
         -o -name .turbo \) -prune -o \
      -name .git \( -type d -o -type f \) -print -prune 2>/dev/null |
    while IFS= read -r p; do
      root=${p%/.git}; root=${root#./}
      [ "$root" = "." ] && continue
      [ -f "$p" ] && continue
      anc=$(dirname "$root")
      nested=0
      while [ "$anc" != "." ] && [ "$anc" != "/" ]; do
        if [ -e "$anc/.git" ]; then nested=1; break; fi
        anc=$(dirname "$anc")
      done
      [ "$nested" -eq 0 ] && echo "$root"
    done | wc -l | tr -d ' '
  )
}
# END TESTED REPO COUNTER
count_repos_below .

# C. Is the workspace one level down? ALWAYS run this, whatever A and B said.
for c in */; do
  n=$(count_repos_below "$c")
  [ "$n" -ge 2 ] && echo "workspace candidate: $c ($n repos)"
done

# D. Team-owned tooling? (the repo commits .claude/ content or a CLAUDE.md)
git ls-files .claude CLAUDE.md 2>/dev/null | head -5
```

Note for `zsh` users: an unmatched glob aborts the command instead of returning nothing. Run these in `bash`, or `setopt NULL_GLOB` first.

**Case A — no `.git` in THIS directory but 2+ repositories live below it, at any depth** → this is a workspace folder, not a codebase. Jump to "Workspace mode" below. Do NOT stop with "not a git repo".

A workspace often lives *inside* a repo — a parent repo holding docs and skills, with the projects cloned into `repos/`. That is why check C runs unconditionally: in that layout A says "this dir is a repo", D says "team-owned", and an agent reading the cases in order would settle on single-repo onboarding and never look down.

If C names a folder, say so and run workspace mode **there**. The outer repo is then a sibling of the workspace, not a member: discovery starts at the workspace root, so the outer repo stays outside the graph. Say that out loud rather than letting the user assume it was scanned.

**Case B — tracked `.claude/` files or a CLAUDE.md exist** → this repo belongs to a team, and your onboarding artifacts are personal notes, not team deliverables. Announce it:

> "This repo has team-owned Claude tooling (committed `.claude/` or CLAUDE.md). I'll write the onboarding package as `*.local.md` files and keep them out of `git status` so nothing personal shows up in the team's diff."

Then for this entire run: use the `.local.md` variant of every output (`conventions.local.md`, `architecture-map.local.md`, `journeys-diagram.local.md`, `onboarding.local.md`) and offer to exclude them locally:

```bash
# `**/` matches zero or more directories, so this one line covers both
# .claude/conventions.local.md and .claude/lessons/mistakes/*.local.md.
grep -qF '.claude/**/*.local.md' .git/info/exclude 2>/dev/null || \
  printf '# personal claude-workspace artifacts\n.claude/**/*.local.md\n' >> .git/info/exclude
```

Why `.git/info/exclude` and not `.gitignore`: `.gitignore` is a committed, shared file — editing it puts YOUR tooling in THEIR diff, which is exactly what this mode avoids. `.git/info/exclude` behaves identically but never leaves your machine.

If neither case applies, continue to Phase 1 — the classic single-repo flow.

## Phase 1 — Sanity check

Confirm the user is in a git-tracked codebase that's NOT trivially empty:

```bash
test -d .git || echo "Not a git repo"
test -f package.json || test -f Cargo.toml || test -f pyproject.toml || test -f go.mod || echo "Unknown project type"
find . -type f -name "*.ts" -o -name "*.tsx" -o -name "*.py" -o -name "*.go" -o -name "*.rs" 2>/dev/null | grep -v node_modules | head -1
```

If it's not a real codebase (and Phase 0 didn't route to Workspace mode), stop: *"I don't see a recognizable project structure here. Run `/onboard` inside a project root (where package.json / Cargo.toml / etc. lives), or in a workspace folder containing your repos."*

## Phase 1.5 — First-run preference: commit attribution

Only on the FIRST onboard of a repo (no `.claude/onboarding.md` or `.local` variant exists yet). Skip entirely on re-runs. Runs AFTER the sanity check on purpose: never interrogate the user in a folder that Phase 1 is about to reject.

First check whether the repo already legislates this (CLAUDE.md only — a `GIT ETIQUETTE` line in the conventions file is a recorded preference, not repo law, and must not short-circuit this check):

```bash
grep -i "co-authored-by" CLAUDE.md 2>/dev/null | head -3
```

If a rule exists, announce it — *"This repo's CLAUDE.md already states a commit-attribution rule; respecting it"* — and move on without asking. Otherwise ask, once:

> "One repo preference, asked only on this first onboard: when I commit here, should commit messages include the `Co-Authored-By: Claude` trailer?
> 1. **Yes** — transparent AI attribution in the git history (what this toolkit's own repo does)
> 2. **No** — clean history, or the team hasn't decided a policy
>
> I'll record the answer in the conventions file so `/safe-commit` and future sessions honor it without re-asking."

Carry the answer into Phase 2: when `/conventions` writes its report, append this section to that same file:

```markdown
## GIT ETIQUETTE

- Co-Authored-By: Claude trailer in commits: <YES|NO> (set on first /onboard, <date>)
```

Precedence downstream: an explicit rule in the repo's own CLAUDE.md always wins over this recorded preference.

## Phase 2 — Run /conventions

Invoke `/conventions` as if the user did. Use the default save location (`.claude/conventions.md`) unless they specify otherwise.

After it completes, capture the result. Note the high-level patterns found (import style, naming, error handling, test framework).

## Phase 3 — Run /architecture

Invoke `/architecture` as if the user did. Default save location is `.claude/architecture-map.md`.

Capture what was found: stack, schema, API surface, auth pattern, integrations.

## Phase 4 — Run /journeys

Invoke `/journeys` as if the user did. Default save location is `.claude/journeys-diagram.md`.

For the journeys selection step, **suggest 3-5 most important ones** automatically (don't make the user pick from 10). Auth flow, payment flow if applicable, and 1-2 main feature flows. Tell the user which you're picking and why.

## Phase 5 — Produce the onboarding summary

Create `.claude/onboarding.md` (or `.claude/onboarding.local.md` if `.gitignore` covers it, or always when Phase 0 flagged team-owned tooling) with this exact format:

```markdown
# Onboarding — <project name>

*Generated by `/onboard` on <date>. The three files referenced below are your cheat sheet.*

## What this is (1 line)

<inferred from package.json description + README + code shape>

## The three persistent artifacts

| File | What it tells you |
|---|---|
| [`conventions.md`](./conventions.md) | How the code looks: import style, naming, error patterns, test framework |
| [`architecture-map.md`](./architecture-map.md) | What the parts are: stack, schema, API routes, auth, integrations |
| [`journeys-diagram.md`](./journeys-diagram.md) | What the code does: visual flow diagrams of <N> main user journeys |

Open them in this order. Read each in 3-5 minutes. Total ramp time: ~15 min.

## Top 5 files to read first

Based on the architecture scan, these are the files that will most often answer "where does this happen?":

1. **`<path>`** — <why important: 1 sentence>
2. **`<path>`** — <why>
3. **`<path>`** — <why>
4. **`<path>`** — <why>
5. **`<path>`** — <why>

If the user passed context in `$ARGUMENTS` (e.g., "focus on backend"), prioritize files matching that focus.

## Mental model for the system

In 3-5 sentences, describe the system's flow at the highest level. Example:

> "This is a Next.js SaaS for X. Users sign up via Supabase Auth (PKCE flow), and a Postgres trigger provisions their profile. The main feature is Y, which lives in `<files>`. Payments flow through Lemon Squeezy webhooks (idempotent via dedup table). Analytics fire to PostHog. Telegram alerts notify the operator on key events."

This is meant to be the kind of explanation you'd give a new hire on day one.

## What to ask the team / read in the wiki

Things the code didn't tell us, that you'd want to know on day one:

- <gap 1, e.g., "What's the deployment process? I see Vercel hooks but no deploy.yml">
- <gap 2, e.g., "Are there staging/test environments? Couldn't find env config for them">
- <gap 3>
- ...

## What's NOT documented (honest gaps from the scan)

- <list anything the three scans marked as TBD>
```

## Phase 6 — Hand off

Output:

> "Onboarding package ready in `.claude/`:
> - `conventions.md` (style)
> - `architecture-map.md` (structure)
> - `journeys-diagram.md` (flows)
> - `onboarding.md` (the summary + suggested reading order)

(Use the `*.local.md` names throughout when Phase 0 Case B applied.)
>
> Total ramp time: ~15 min to read all four. After that, you'll have a working mental model of the system.
>
> When you're ready to make changes, run `/work` — it'll auto-load the conventions file as context. Or `/quick-work` for small edits."

If `~/.claude/skills/adopt/SKILL.md` exists, add one line:

> "Want to tailor the rest of the toolkit to this repo? Run `/adopt` — it recommends which capabilities fit and installs only those."

## Workspace mode (parent folder with multiple repos)

The folder is not a codebase — it's a workspace: every directory with `.git` is its own project, with its own stack, conventions, and team. They do not have to be direct children: `repos/<domain>/<repo>/` is the recommended layout, and a flat workspace keeps working unchanged. Onboarding it as ONE codebase would blend incompatible conventions into a muddled report, so don't. Produce two artifacts instead:

### 0. Inventory — find every repo before writing anything

The tree is the source of truth for **where** repos are; the INDEX is derived from it. Discover recursively, compare with what the INDEX already lists, and show the diff before regenerating the table.

The Phase 0 inventory and the copy in the self-contained Join must classify repositories identically. When changing one discovery definition, update the other and re-run both against flat, grouped, nested, worktree and submodule fixtures.

A repository is a directory with `.git` — a directory for a normal clone, a file for a worktree or a submodule. Three things are **reported but not counted** as independent repos:

- **Worktrees** (`.git` is a file pointing into `.git/worktrees/`): the same history as their main clone. Counting one duplicates every handle and every edge.
- **Submodules** (`.git` is a file pointing into `.git/modules/`, or the path is listed in a parent's `.gitmodules`): owned by the parent repo, usually not checked out.
- **Repos nested inside another repo** (`.git` is a directory under a directory that is itself a repo): vendored code, an embedded experiment, or a clone someone forgot to move out. Never assume it is a workspace member.

```bash
# BEGIN TESTED REPO DISCOVERY — keep both copies aligned with tests/discover-repos.test.sh
discover_repos() {
  find . \
    \( -name node_modules -o -name .venv -o -name venv -o -name vendor \
       -o -name dist -o -name build -o -name target -o -name .next \
       -o -name .turbo \) -prune -o \
    -name .git \( -type d -o -type f \) -print -prune 2>/dev/null |
  while IFS= read -r p; do
    root=${p%/.git}; root=${root#./}
    [ -z "$root" ] && root=.
    [ "$root" = "." ] && continue

    if [ -f "$p" ]; then
      case "$(cat "$p" 2>/dev/null)" in
        *"/.git/modules/"*) echo "SUBMODULE $root" >&2 ;;
        *)                  echo "WORKTREE $root" >&2 ;;
      esac
      continue
    fi

    anc=$root
    while [ "$anc" != "." ] && [ "$anc" != "/" ]; do
      anc=$(dirname "$anc"); [ "$anc" = "." ] && break
      if [ -e "$anc/.git" ]; then
        if [ -f "$anc/.gitmodules" ] && \
           git -C "$anc" config -f .gitmodules --get-regexp '^submodule\..*\.path$' 2>/dev/null \
             | awk '{print $2}' | grep -qxF "${root#"$anc"/}"; then
          echo "SUBMODULE $root (inside $anc)" >&2
        else
          echo "NESTED $root (inside $anc)" >&2
        fi
        continue 2
      fi
    done
    echo "$root"
  done | sort
}
# END TESTED REPO DISCOVERY
REPOS=$(discover_repos)
```

The diagnostics are not noise: they answer "why isn't this repo in the index?". Print them and name the bucket each skipped path fell into. A nested repo is sometimes a real member the user wants — ask, and only then add it by hand with a note in the INDEX. If a repo path contains whitespace, discovery and the INDEX can represent it, but confirm the complete join path preserves it before deriving edges; do not silently split it into multiple repo names.

**The `repos/` convention.** Put every clone under one `repos/` container, grouped by domain when the organization has domains:

```
workspace/
├── INDEX.md
├── .claude/todos.md
└── repos/
    ├── cep/APP02504-martech-core-api/
    ├── cep/APP02504-mktg-cep-web/
    └── retail-media/APP02584-retail-media-service/
```

Why a container instead of one folder per team at the root: it gives the agent one place to look for cross-repo work, keeps workspace memory (`INDEX.md`, `.claude/`, docs) visually separate from code, and leaves room for domain grouping without inventing a new rule per team. It is a convention, not a requirement — discovery is recursive, so both layouts work. Never move an existing clone to adopt it without the user's explicit OK: a path change breaks links, sessions, and worktrees.

**Diff before regenerating.** Parse the existing Repos table (the first table whose header cell is `Repo`), compare it with the discovery output, and show new / missing / likely-moved rows. "Moved" is a heuristic — the old path is gone and a new path has the same directory name. Say "likely moved" and ask; do not silently rewrite history.

```bash
INDEXED=$(awk '
  /^\|/ && !in_table {
    n = split($0, c, "|"); h = c[2]
    gsub(/^[ \t]+|[ \t]+$/, "", h)
    if (h == "Repo") { in_table = 1; next }
  }
  in_table && !/^\|/ { exit }
  in_table {
    n = split($0, c, "|"); cell = c[2]
    gsub(/^[ \t]+|[ \t]+$/, "", cell)
    if (cell ~ /^-+$/) next
    gsub(/`/, "", cell); sub(/\/$/, "", cell)
    if (cell != "") print cell
  }
' INDEX.md 2>/dev/null | sort)

NEW=$(comm -23 <(printf '%s\n' "$REPOS") <(printf '%s\n' "$INDEXED"))
GONE=$(comm -13 <(printf '%s\n' "$REPOS") <(printf '%s\n' "$INDEXED"))

# A missing path and a new path with the same final directory name are a
# likely move, not a proven rename. Keep the raw NEW/GONE lists visible too.
MOVED=$(awk -F/ '
  FILENAME==ARGV[1] {
    if (NF) { new_count[$NF]++; new_paths[$NF]=new_paths[$NF] (new_paths[$NF]?" | ":"") $0 }
    next
  }
  NF { gone_count[$NF]++; gone_paths[$NF]=gone_paths[$NF] (gone_paths[$NF]?" | ":"") $0 }
  END {
    for (base in new_count) if (base in gone_count) {
      if (new_count[base]==1 && gone_count[base]==1)
        print "MOVED\t" gone_paths[base] "\t" new_paths[base]
      else
        print "AMBIGUOUS\t" base "\t" gone_paths[base] "\t" new_paths[base]
    }
  }
' <(printf '%s\n' "$NEW" | sed '/^$/d') <(printf '%s\n' "$GONE" | sed '/^$/d'))
count_lines() { printf '%s\n' "$1" | grep -c . || true; }
NMOVED=$(printf '%s\n' "$MOVED" | awk -F '\t' '$1=="MOVED"{n++} END{print n+0}')
NAMBIGUOUS=$(printf '%s\n' "$MOVED" | awk -F '\t' '$1=="AMBIGUOUS"{n++} END{print n+0}')
printf 'new: %s, missing: %s, likely moved: %s, ambiguous basename matches: %s\n' \
  "$(count_lines "$NEW")" "$(count_lines "$GONE")" "$NMOVED" "$NAMBIGUOUS"
printf '%s\n' "$NEW" | grep . | sed 's/^/  new: /' || true
printf '%s\n' "$GONE" | grep . | sed 's/^/  missing: /' || true
printf '%s\n' "$MOVED" | awk -F '\t' '
  $1=="MOVED" {printf "  likely moved: %s -> %s\n", $2, $3}
  $1=="AMBIGUOUS" {printf "  ambiguous basename %s: missing [%s], new [%s]\n", $2, $3, $4}
'
```

Show the report even when everything matches (`new: 0, missing: 0, likely moved: 0, ambiguous basename matches: 0`). Silence is ambiguous: it looks the same as a diff that never ran. A likely move may also appear in the raw new/missing lists; do not silently relabel it. Only report a likely move when exactly one missing and one new path share a basename. If either side has multiple matches, report the ambiguity and leave every path in the raw new/missing lists. Only after the user sees the report, regenerate the table.

### 1. handles.md — what each repo answers to (this is what makes routing possible)

Do this before the INDEX, because the INDEX is derived from it.

The problem it solves, measured on a real workspace: grepping for a repo's **directory name** `tg-oss` finds 6 files. Grepping for the name it publishes under, `@teselagen/ui`, finds 1011. Same dependency, 168x apart. **You can grep for what a repo calls; you cannot grep for what it is called** — so the name is the one thing worth writing to disk.

Write `<repo>/.claude/handles.local.md` in **every** repo, team-owned or not. `<repo>` is the relative path discovery printed (`cep/x`, `repos/retail-media/y`), not a bare name — the path is what keeps two repos with the same directory name apart. These are your personal routing notes, never a team deliverable, so they are always the `.local` variant. Add the exclude line in each repo — do not assume it is already there, it usually is not:

```bash
grep -qF '.claude/**/*.local.md' .git/info/exclude 2>/dev/null || \
  printf '# personal claude-workspace artifacts\n.claude/**/*.local.md\n' >> .git/info/exclude
```

Format — two header keys, one block, one date, no nesting:

```
repo: tg-copilot
aka: langgraph | qdrant | copilot

serves:
- @teselagen/tg-tool-client :: client/typescript/
- COPILOTKIT_URL            :: src/copilotkit_runtime_api/

scanned: <date>
```

**The two lines do different jobs, and confusing them is the main way this goes wrong.**

`aka:` is **vocabulary**. Bare product and service names — `langgraph`, `qdrant`, `piston`, `lims` — that let a reader map a task phrase ("the langgraph service is timing out") onto a repo. They feed the INDEX's "Names" section. They are **not** used to derive edges.

Moving bare names here removes them from the edge graph but not from the reader's path: "Names" is the first thing Routing consults, so a bad `aka:` misroutes instead of inventing an edge, and no script will catch it. Three rules, applied by hand:

- **No common English words.** `roadmap`, `dashboard`, `gateway` will match a task phrase that has nothing to do with the repo.
- **Flag collisions explicitly.** If a name also means something else (`gae` is both an image here and Google App Engine; `aiworker` is both a directory here and an uncloned repo), write the qualifier next to it in "Names". An ambiguous alias that looks certain is worse than none.
- **Drop an alias for a subcomponent.** A name that refers to one folder inside the repo, not to the repo, sends whole tasks to the wrong place.

`serves:` is **addresses**. Qualified strings another repo would literally contain if it talked to this one: package names, env vars naming this service, deployable names. Read it as *these are the strings another repo would contain if it talked to me, and here is what implements each one.* Only these feed the join.

Why the split, measured: a run that put bare names in `serves:` produced fourteen new edge rows and **not one new true dependency**. Six were backed by code, six were real pairs whose only evidence was prose, one recorded where code had been copied from, and one was an outright false pair pointing the wrong way — a comment in a gateway repo describing its *consumer* became an edge *to* that consumer. One bare name alone supplied 73% and 81% of the hits on two pairs it did not discover. Word boundaries fix substring noise; they cannot tell a call from a sentence, and prose is where product names live.

**Where handles come from**, in descending order of reliability:

1. **Published package names.** `git ls-files '*package.json' 'pyproject.toml'` — take the `name` field. Skip anything private, and skip vendored upstream code and example/demo packages: a repo that vendors a framework will otherwise claim that framework's name. Check `private` loosely — it appears as both `true` and `"true"` in the wild.
2. **Deployable names in your own manifests.** `git ls-files 'docker-compose*' 'k8s/**/*.yaml' 'Dockerfile*'`. Only count a name if **this repo builds it** — a deploy repo's manifests name everyone's services, and claiming them makes that repo appear to serve half the platform.
3. **Artifact names.** Not every dependency is a call. A repo can depend on another through what it *produces*: its GitHub slug (`Org/repo`), a storage bucket its CI writes, a published report path. These leave clean, greppable traces and belong in `serves:` on the repo that produces the artifact. Skipping this category cost a real edge in a live run — a test-analytics repo that reads another repo's CI reports had no detectable relationship at all, because nothing it referenced was a service address.

4. **The env var peers use to reach you.** This one is backwards by default and needs care: the `*_URL` variables inside a repo are overwhelmingly the ones it **consumes**, not the ones it answers to. `lims` contains `WALLET_API_URL` because it *calls* the wallet, not because it *is* the wallet. Only claim such a variable as a handle if you can see this repo **serving** that address — it appears in this repo's own deploy manifest as its published host, or its value points at this repo's service. When in doubt leave it out; a wrongly claimed variable invents an inbound edge that does not exist.

For the `:: path` on an env-var handle, point at the directory that answers the requests (`server/`, `gateway/`), not at a file that merely mentions the name. If you cannot tell, write `::` with the repo root and say so in the INDEX.

**Which strings belong in `serves:`:**

- At least 3 characters, and **qualified** — it carries a scope, a separator, or a casing that marks it as an address rather than a word: `@scope/name`, `SOME_SERVICE_URL`, `my-service-internal-lb`. A bare lowercase product name belongs in `aka:`.
- **Never** a generic name that half the ecosystem uses. Blocklist, enforced by the join: `API_URL`, `BASE_URL`, `HOST_URL`, `DATABASE_URL`, `DB_HOST`, `REDIS_URL`, `PORT`, `GATEWAY_URL`, `BACKEND_URL`, `FRONTEND_URL`, `SERVICE_URL`, `WEBHOOK_URL`, `API_BASE_URL`, `CLIENT_URL`, `PUBLIC_URL`. Measured: five of these alone carried 693 hits across one workspace and would have connected nearly every pair of repos.
- **Hostnames deserve their own entry.** Word boundaries treat `-` as part of the word, so a handle `tg-gateway` no longer matches `tg-gateway-dev.example.net` — and that hostname is often how peers actually reach the service. If a repo publishes one, list it: twelve real references went uncounted in one run because nobody did.

Two source rules that look right and are not:

- *"Only count a name if this repo builds it"* wrongly excludes a Deployment this repo owns that runs an upstream image (`qdrant`, `redis`, `postgres`). But "who owns the manifest" alone is equally wrong, and the two together leave names nobody may claim: a deploy repo writes the manifest for a service whose code lives elsewhere, so the first rule excludes it from the deploy repo and the second excludes it from the code repo. **The owner is the repo whose code answers the request.** A deploy repo naming someone else's service is a *caller*, which is exactly what the join should detect; it does not get to serve that name.
- *"Skip anything private"* wrongly excludes a private root package whose name is the product itself. Skip private **sub**packages and vendored code; keep the name the repo is known by — in `aka:`, since it will be a bare word.

If a repo has no distinctive address, leave `serves:` empty and say so. An empty block is honest; an invented handle is not.

### 2. INDEX.md — the roll-up, with derived routing

Light scan per child repo for the table. Everything below "Repos" is **generated output**:

```markdown
# <folder name> — workspace index

*Repo table by `/onboard`. Everything below "Routing" is DERIVED — regenerated <date> —
except "Edges ruled out", which is authored. Do not hand-edit the derived sections:
fix the repo's .claude/handles.local.md and re-run the join at the bottom.*

## Routing — read this before opening any repo

1. Look up every proper noun in the task under "Names". That maps task vocabulary
   onto a repo AND a path inside it.
2. Read the "Edges" rows for the repos you hit. One hop. Stop.
3. Open only those repos, starting at the paths "Names" gave you.
4. A name absent from "Names" is not necessarily absent from the workspace —
   check "Unmatched" before concluding anything.
5. If the date above is old, re-run the join at the bottom of this file.

## Repos
| Repo | What it is | Stack | Last activity | Onboarding |
|---|---|---|---|---|

## Names
<every repo's `aka:` vocabulary AND its `serves:` addresses, grouped by repo,
 with paths. This is the section a reader searches; both lines feed it.>

## Edges — derived <date>, counts are matches
| From | To | Matched handle | Hits |
|---|---|---|---|

## Edges ruled out — AUTHORED, not derived
<a row you verified as false, with the reason, so the next regeneration does not
 re-present it as new. The only hand-written thing below "Routing"; label it as
 such. If the join stops producing a row listed here, delete the row.>

## Inbound — inverted from Edges. Never authored.

## Unmatched — references no handle claims
<by category, see below>

## Known blind spots — not detectable by this method

## Join — the command that regenerates the three sections above
<paste the exact script, so the file carries its own instructions>
```

The `Repo` cell is the path discovery printed, with a trailing `/` (`cep/x/`, `repos/retail-media/y/`). Nested paths are not flattened: the path is how a reader finds the repo and how the join reaches it.

**The join.** Run from the workspace root, in `bash`. It picks its own regex engine, enforces the blocklist, and reports what it threw away:

```bash
BLOCK='^(API_URL|BASE_URL|HOST_URL|DATABASE_URL|DB_HOST|REDIS_URL|PORT|GATEWAY_URL|BACKEND_URL|FRONTEND_URL|SERVICE_URL|WEBHOOK_URL|API_BASE_URL|CLIENT_URL|PUBLIC_URL)$'
MIN_HITS=2
INDEX=INDEX.md
TMPERR=$(mktemp)
trap "rm -f $TMPERR" EXIT

# Recursive discovery: a repo is any directory with .git, at any depth.
# Worktrees, submodules and repos nested inside another repo are reported and
# skipped — the first two duplicate history, the third is usually vendored.
# BEGIN TESTED REPO DISCOVERY — keep both copies aligned with tests/discover-repos.test.sh
discover_repos() {
  find . \
    \( -name node_modules -o -name .venv -o -name venv -o -name vendor \
       -o -name dist -o -name build -o -name target -o -name .next \
       -o -name .turbo \) -prune -o \
    -name .git \( -type d -o -type f \) -print -prune 2>/dev/null |
  while IFS= read -r p; do
    root=${p%/.git}; root=${root#./}
    [ -z "$root" ] && root=.
    [ "$root" = "." ] && continue

    if [ -f "$p" ]; then
      case "$(cat "$p" 2>/dev/null)" in
        *"/.git/modules/"*) echo "SUBMODULE $root" >&2 ;;
        *)                  echo "WORKTREE $root" >&2 ;;
      esac
      continue
    fi

    anc=$root
    while [ "$anc" != "." ] && [ "$anc" != "/" ]; do
      anc=$(dirname "$anc"); [ "$anc" = "." ] && break
      if [ -e "$anc/.git" ]; then
        if [ -f "$anc/.gitmodules" ] && \
           git -C "$anc" config -f .gitmodules --get-regexp '^submodule\..*\.path$' 2>/dev/null \
             | awk '{print $2}' | grep -qxF "${root#"$anc"/}"; then
          echo "SUBMODULE $root (inside $anc)" >&2
        else
          echo "NESTED $root (inside $anc)" >&2
        fi
        continue 2
      fi
    done
    echo "$root"
  done | sort
}
# END TESTED REPO DISCOVERY
REPOS=$(discover_repos)
[ -z "$REPOS" ] && { echo "no git repos here" >&2; exit 1; }

# handle <TAB> the repo that serves it
MAP=$(while IFS= read -r r; do
        [ -n "$r" ] || continue
        awk -v repo="$r" -F' :: ' '/^serves:/{s=1;next} /^scanned:/{s=0} s&&/^- /{sub(/^- /,"");gsub(/ +$/,"",$1);print $1"\t"repo}' \
          "$r"/.claude/handles*.md 2>/dev/null
      done <<< "$REPOS")
ALL=$(printf '%s\n' "$MAP" | cut -f1 | sort -u)
DUP=$(printf '%s\n' "$MAP" | sort -u | cut -f1 | uniq -d)

SHORT=$(printf '%s\n' "$ALL" | grep -vE '^.{3,}$')
BLOCKED=$(printf '%s\n' "$ALL" | grep -E "$BLOCK")
# Qualified = has a separator/scope, or is an ALL-CAPS env-var shape.
# Any-uppercase is too loose: a bare proper noun like `Piston` would pass.
QUAL='[@/_.-]|^[A-Z0-9]+$'
BARE=$(printf '%s\n' "$ALL" | grep -E '^.{3,}$' | grep -vE "$BLOCK" | grep -vE "$QUAL")
KEEP=$(printf '%s\n' "$ALL" | grep -E '^.{3,}$' | grep -vE "$BLOCK" | grep -E "$QUAL")

report() { echo "== $1 =="; if [ -n "$2" ]; then printf '%s\n' "$2"; else echo "(none)"; fi; echo; }
report "dropped: shorter than 3" "$SHORT"
report "dropped: blocklisted generic" "$BLOCKED"
report "dropped: unqualified, belongs in aka:" "$BARE"

# Longest first: PCRE alternation is leftmost-FIRST, so a handle that prefixes
# another would otherwise swallow every match of the longer one.
# Escape every metacharacter: one unescaped '+' aborts the scan with an error.
HANDLES=$(printf '%s\n' "$KEEP" | awk '{print length"\t"$0}' | sort -rn -k1,1 | cut -f2- \
          | sed 's/[][\\.^$*+?(){}|\/]/\\&/g' | paste -sd'|' -)

FIRST=$(printf '%s\n' "$REPOS" | head -1)
git -C "$FIRST" grep -qP '(?<!\x01)x' -- . >/dev/null 2>&1
[ $? -eq 128 ] && ENGINE=ere || ENGINE=pcre
echo "== engine: $ENGINE =="; echo

scan() {
  if [ "$ENGINE" = pcre ]; then
    git -C "$1" grep -hoIP "(?<![A-Za-z0-9_-])(?:$HANDLES)(?![A-Za-z0-9_-])" \
        -- '*.ts' '*.tsx' '*.js' '*.jsx' '*.py' '*.go' '*.yaml' '*.yml' 'Dockerfile*' 2>/dev/null
  else
    git -C "$1" grep -hoIE "(^|[^A-Za-z0-9_-])($HANDLES)([^A-Za-z0-9_-]|\$)" \
        -- '*.ts' '*.tsx' '*.js' '*.jsx' '*.py' '*.go' '*.yaml' '*.yml' 'Dockerfile*' 2>/dev/null \
      | sed -E 's/^[^A-Za-z0-9_@]//; s/[^A-Za-z0-9_-]$//'
  fi
}

RAW=$(while IFS= read -r r; do
        [ -n "$r" ] || continue
        scan "$r" | sort | uniq -c | awk -v repo="$r" '{handle=$2; for(i=3;i<=NF;i++) handle=handle " " $i; printf "%s\t%d\t%s\n",repo,$1,handle}'
      done <<< "$REPOS")

# Rows you already investigated and disproved: "from -> to via handle : reason".
# Backticks stripped, because that is how a handle gets written in markdown and
# an unstripped one failed to match in silence.
RULED=$(awk '/^## Edges ruled out/{r=1;next} /^## /{r=0}
             r && /^[-*]/ && /->/ && / via /{print}' "$INDEX" 2>/dev/null \
        | tr -d '`' | sed -E 's/^[-* ]*//; s/ *:.*//' \
        | sed -E 's/ *-> */\t/; s/ +via +/\t/' | sort -u)

# Threshold applies per PAIR, not per row: two handles naming the same service
# are evidence for one edge, and splitting them must not drop it.
DERIVED=$(awk -F '\t' -v min="$MIN_HITS" '
  FNR==1 { part++ }
  part==1 { split($0,F,"\t"); if(F[1]!="") owner[F[1]]=F[2]; next }
  part==2 { if($0!="") out[$0]=1; next }
  { from=$1; cnt=$2+0; h=$3; to=owner[h]
    if (to=="" || to==from) next
    if ((from"\t"to"\t"h) in out) { used[from"\t"to"\t"h]=1; next }
    rows[++n]=from"\t"to"\t"h"\t"cnt; pair[from"\t"to]+=cnt }
  END{ for(i=1;i<=n;i++){ split(rows[i],R,"\t")
         if (pair[R[1]"\t"R[2]] >= min) print rows[i] }
       for(k in out) if (!(k in used)) print "STALE\t"k > "/dev/stderr" }
' <(printf '%s\n' "$MAP") <(printf '%s\n' "$RULED") <(printf '%s\n' "$RAW") 2>"$TMPERR" \
  | sort -t"$(printf '\t')" -k1,1 -k2,2 -k4,4rn)

NRULED=$(printf '%s\n' "$RULED" | grep -c '[^[:space:]]')
NSTALE=$(grep -c '^STALE' "$TMPERR" 2>/dev/null || echo 0)
echo "== ruled out: $NRULED entries read, $((NRULED-NSTALE)) matched a row, $NSTALE matched nothing =="
[ "$NSTALE" -gt 0 ] && { echo "   these no longer appear in the scan and can be deleted:"
                         sed -n 's/^STALE\t/   - /p' "$TMPERR" | tr '\t' ' '; }
echo

echo "## Edges — derived $(date +%F), counts are matches"
echo
echo "| From | To | Matched handle | Hits |"
echo "|---|---|---|---|"
printf '%s\n' "$DERIVED" | awk -F'\t' 'NF==4{printf "| `%s` | `%s` | `%s` | %d |\n",$1,$2,$3,$4}'
echo
echo "## Inbound — inverted from Edges. Never authored."
echo
printf '%s\n' "$DERIVED" | awk -F'\t' 'NF==4{k=$2"\t"$1; sum[k]+=$4}
  END{ for(k in sum){ split(k,P,"\t"); n[P[1]]++; byto[P[1]"\t"n[P[1]]]=P[2]"("sum[k]")"; w[P[1]"\t"n[P[1]]]=sum[k] }
       for(t in n){ line=""
         for(pass=0;pass<n[t];pass++){ best=-1; bi=0
           for(i=1;i<=n[t];i++) if(w[t"\t"i]>best){best=w[t"\t"i];bi=i}
           line=line (line==""?"":", ") byto[t"\t"bi]; w[t"\t"bi]=-2 }
         print "- `"t"` <- "line } }' | sort
echo
SEEN=$(printf '%s\n' "$RAW" | awk -F '\t' '{print $3}' | sort -u)
report "zero hits anywhere (dead weight)" "$(comm -23 <(printf '%s\n' "$KEEP" | sort) <(printf '%s\n' "$SEEN"))"
```

It prints the three derived sections ready to paste: self-matches, sub-threshold rows and anything listed under "Edges ruled out" in the existing INDEX are already gone, and Inbound is inverted from what survives. Nothing below "Routing" is assembled by hand any more.

**The threshold counts per pair, not per row.** Two handles naming the same service are evidence for one edge, so they are summed before the cut and every contributing row is then shown, including single hits. This is not a refinement: applying it per row silently destroyed a real edge the moment a second name for the same host was added, because evidence that had been 2 became 1 and 1. If you ever see an edge vanish after *adding* a handle, this is why.

**On the ERE fallback, treat a low count as soft.** `grep -o` does not overlap, so a handle whose neighbour was consumed by the previous match loses its boundary and goes uncounted — 26 missed in 6,148, enough to move a pair across the cut. The PCRE path has no such gap because a lookaround consumes nothing. The script does not print rows whose pair failed the threshold, so on the fallback a missing edge you expected is worth re-checking by hand before believing it.

**Do not add `*.json` to that glob.** In one real repo 15,922 JSON data files carried a handle string against a few hundred source files, tripling the scan time while burying the signal.

**Timing, measured on six repos with 31,000 files in the largest:** about 2 seconds on the PCRE path, about 25 on the ERE fallback. If the fallback is what you get and it becomes annoying, that is the argument for installing a `git` built with PCRE, not for narrowing the glob.

**The reports print even when empty**, showing `(none)`. Otherwise a silent section is ambiguous: it could mean nothing was dropped, or that this copy of the script has no such check. In one real run 26 of 121 handles were dead weight and nothing said so until it was counted by hand.

**"Edges ruled out" is an input, not a note.** The script reads it from the existing `INDEX.md` and suppresses those rows, so a disproved edge stays disproved across regenerations instead of returning as new. Write each one as `- from -> to via handle : reason` — a list item, with ` via ` present. Backticks around the names are fine and stripped; prose in that section is ignored, since a stray sentence containing an arrow would otherwise suppress a real row in silence. After each run the script reports how many entries it read, how many matched, and names the ones that matched nothing so you know which lines are now stale and can go.

**Unmatched — six categories, not two.** Run the second pass to find what each repo reaches for:

```bash
git -C "$d" grep -hoE '[A-Z][A-Z0-9_]*_(URL|URI|HOST|ENDPOINT)' \
    -- '*.ts' '*.js' '*.py' '*.go' '*.yaml' '*.yml' 2>/dev/null | sort | uniq -c | sort -rn
```

Sort every result that matches no handle into:

- **A repo not cloned here.** The highest-value rows. Name the repo you think it is and quote the value that told you (a deploy manifest usually holds it).
- **A repo that IS here, but no handle covers.** The category most likely to be missed, and the one that shows the method's limit: `GATEWAY_URL` inside a client file is a real edge to the gateway repo, but no handle matches because the variable name does not carry the repo's name. Read the value or the surrounding call to place it.
- **An external vendor.** Stripe, an IdP, a public API. Not routable, but worth listing.
- **Own infrastructure.** Database, cache, queue, tunnel. Not a service dependency.
- **Not a dependency at all.** Test constants, regex fragments, and prefixes the pattern truncated (`ARTIFACT_URI` cut out of `ARTIFACT_URI_SCHEME`). Say so rather than inventing an edge.
- **Undetermined.** You looked and could not place it: no committed value, no catalog entry, read-only usage. Say that, with where you looked. A forced guess in one of the five categories above is worse than an honest sixth.

**A qualified handle is still not proof of a call.** Boundaries remove substring noise and the `aka:` split removes bare-word noise, but a qualified name quoted in a comment or a docstring counts exactly like one in a function call. When an edge's evidence looks thin, read the hits before believing it, and put the ones you disprove in "Edges ruled out".

**Known blind spots.** Record what this method structurally cannot see, so a gap is never read as an absence. The recurring ones: a call made on a relative path against a host held in a shared client object; dispatch through a registry or a slug; a shared URI scheme or route contract that no handle names; and every file type outside the join's glob.

### 3. Full onboarding — per repo, on demand

Don't run three deep scans times N repos unprompted. Ask:

> "Workspace indexed: <N> repos, <M> edges between them. Run the full onboarding (conventions + architecture + journeys) on one of them now? <list, most recently active first>. Each takes a few minutes — the others can be onboarded later by running `/onboard` inside them."

For each chosen repo: `cd` into it and run Phases 0–6 normally. Phase 0 matters here — client repos inside a workspace usually hit Case B (team-owned tooling), so their packages land as `*.local.md` automatically.

After per-repo runs complete, update the INDEX.md "Onboarding" column to link each generated package.

The workspace root usually isn't a git repo, so `INDEX.md` is invisible to every child repo's `git status` — nothing to exclude. If the root IS a repo, apply the Phase 0 Case B rules to it.

## Composition

`/onboard` is the orchestrator. The three commands it runs (`/conventions`, `/architecture`, `/journeys`) are still atomic and invokable independently — you don't NEED to use `/onboard` to get them. But for the day-one experience, this single command is the right entry point.

In workspace mode it also pairs with `/todo` and `/kanban`: a workspace root is where a cross-repo `.claude/todos.md` lives (tasks tagged per repo), and a complex effort can link a board from `.claude/kanban/` at that same root. The optional session-status hook surfaces the focused task from the root at session start.

## What NOT to do

- Don't skip any of the three sub-commands if they fail. If `/conventions` couldn't parse the codebase, surface that error — don't pretend success.
- Don't fabricate the mental model section. If the code didn't tell you what the product does, leave it as `<unclear — ask the team>`.
- Don't suggest more than 5 files to read first. Six is too many for "day one".
- Don't add `Co-Authored-By: Claude` to any generated file.
