#!/usr/bin/env bash
# Install Mauricio's personal skills + templates into ~/.claude/
# These are USER-LEVEL — available in any project, regardless of team config.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/mauroepce/claude-workspace/main/bin/install-personal.sh | bash
#   curl -fsSL .../install-personal.sh | bash -s -- --list
#   curl -fsSL .../install-personal.sh | bash -s -- --only todo,kanban,onboard
#
# What gets installed:
#
# Skills (~/.claude/skills/<name>/SKILL.md). Each one is invokable manually as
# /<name> (same as the old slash commands) AND auto-invocable: Claude reads the
# description and activates the skill when the task matches, without being asked.
#   /work         — spec → generate → review → iterate framework
#   /quick-work   — lite /work for small tasks (single-file edits, fixes)
#   /todo         — persistent task tracking with milestones
#   /kanban       — persistent Markdown board for complex work
#   /issue <N>    — pull GitHub issue, structure context, hand off to /work
#   /debug        — hypothesis-driven debugging, root cause over symptom
#   /conventions  — scan codebase for style/patterns (persists to file)
#   /architecture — scan codebase structure (persists to architecture-map.md)
#   /journeys     — detect user flows, Mermaid sequence diagrams
#   /explain      — explanation from the foundations up (design before symptom)
#   /decision     — capture technical decision with confidence level
#   /code-review  — quality review of staged or specified changes
#   /safe-commit  — /code-review + /security-review + commit with confirmation
#   /safe-push    — full-branch review + push (refuses main without OK)
#   /pr-feedback  — triage PR review comments against recorded context
#   /scaffold     — pick a template and insert it adapted to current context
#   /onboard      — joining a new codebase: runs conventions + architecture + journeys
#   /add-repo     — add a repo to a workspace with a proposed, confirmed destination
#   /isolate      — clean workspace for tests/interviews (prevents context bleed)
#   /commands     — list all installed personal commands with descriptions
#   /adopt        — adopt only the capabilities that fit a workspace
#
# Templates (~/.claude/templates/):
#   backend/      express-endpoint, nest-controller, next-api-route
#   frontend/     next-page, react-form
#   utils/        async-retry, result-type, zod-helpers
#   tests/        vitest-setup
#
# Existing files with the same names are backed up before being replaced:
# *.bak, then *.bak.1, *.bak.2, ... so an earlier backup is never overwritten.
# Files whose content is unchanged are skipped, so re-runs stay quiet and do
# not accumulate backups. Downloads land in a temp file first: a failed
# download leaves the installed file untouched.
# Legacy slash-command files (~/.claude/commands/<name>.md) from pre-skills
# versions are removed automatically — the skill replaces them 1:1.

set -euo pipefail

REPO="mauroepce/claude-workspace"
BRANCH="main"
RAW="${CLAUDE_WORKSPACE_RAW:-https://raw.githubusercontent.com/${REPO}/${BRANCH}}"

PERSONAL_SKILLS=(
  "work"
  "quick-work"
  "todo"
  "kanban"
  "issue"
  "debug"
  "conventions"
  "architecture"
  "journeys"
  "explain"
  "decision"
  "code-review"
  "safe-commit"
  "safe-push"
  "pr-feedback"
  "scaffold"
  "onboard"
  "add-repo"
  "isolate"
  "commands"
  "adopt"
)

# Stale command files from previous versions — remove on install to avoid confusion.
STALE_COMMANDS=(
  "architecture-map"
  "journeys-diagram"
)

TEMPLATES=(
  "README.md"
  "backend/express-endpoint.ts"
  "backend/nest-controller.ts"
  "backend/next-api-route.ts"
  "frontend/next-page.tsx"
  "frontend/react-form.tsx"
  "utils/async-retry.ts"
  "utils/result-type.ts"
  "utils/zod-helpers.ts"
  "tests/vitest-setup.ts"
  "ci/claude-review.yml"
)

# Subagents: separate Claude instances with their own context and restricted
# tools. code-reviewer has NO write tools — structural separation of powers.
AGENTS=(
  "code-reviewer"
)

COMMANDS_DIR="$HOME/.claude/commands"
SKILLS_DIR="$HOME/.claude/skills"
TEMPLATES_DIR="$HOME/.claude/templates"
AGENTS_DIR="$HOME/.claude/agents"

MODE="all"
ONLY=""

while [ $# -gt 0 ]; do
  case "$1" in
    --list)
      MODE="list"; shift ;;
    --only)
      [ $# -ge 2 ] || { echo "✗ --only needs a comma-separated list of ids" >&2; exit 1; }
      ONLY="$2"; MODE="only"; shift 2 ;;
    --only=*)
      ONLY="${1#*=}"; MODE="only"; shift ;;
    -h|--help)
      echo "Usage: install-personal.sh [--list] [--only id1,id2,...]"
      echo "  (no flags)  install every skill, template and agent"
      echo "  --list      print the capability catalog and exit"
      echo "  --only ...  install the listed capabilities plus their hard dependencies"
      exit 0 ;;
    *)
      echo "✗ Unknown option: $1" >&2
      echo "  Usage: install-personal.sh [--list] [--only id1,id2,...]" >&2
      exit 1 ;;
  esac
done

CATALOG_URL="${RAW}/skills/adopt/capabilities.tsv"
CATALOG_TMP="$(mktemp)"
INSTALL_TMP=""
cleanup_tmp_files() {
  rm -f "$CATALOG_TMP"
  [ -z "$INSTALL_TMP" ] || rm -f "$INSTALL_TMP"
}
trap cleanup_tmp_files EXIT
CATALOG_OK=0
if curl -fsSL "$CATALOG_URL" -o "$CATALOG_TMP" 2>/dev/null; then
  CATALOG_OK=1
elif [ "$MODE" = "only" ] || [ "$MODE" = "list" ]; then
  echo "✗ Could not download the capability catalog from $CATALOG_URL" >&2
  if [ "$MODE" = "only" ]; then
    echo "  --only needs the catalog to validate ids and resolve dependencies." >&2
  fi
  exit 1
else
  echo "  ⚠ Could not download the capability catalog from $CATALOG_URL" >&2
  echo "  /adopt will be installed without a catalog; re-run later to fix." >&2
fi

catalog_has_id() {
  awk -F '\t' -v id="$1" '$1 == id { found = 1 } END { exit found ? 0 : 1 }' "$CATALOG_TMP"
}

RESOLVED=""
resolve_id() {
  local id="$1" deps dep
  local IFS=','
  case ",${RESOLVED}," in
    *",${id},"*) return 0 ;;
  esac
  RESOLVED="${RESOLVED:+${RESOLVED},}${id}"
  deps="$(awk -F '\t' -v id="$id" '$1 == id { print $3; exit }' "$CATALOG_TMP")"
  [ -z "$deps" ] && return 0
  for dep in $deps; do
    [ -z "$dep" ] && continue
    if ! catalog_has_id "$dep"; then
      echo "✗ Catalog error: ${id} requires unknown capability '${dep}'" >&2
      exit 1
    fi
    resolve_id "$dep"
  done
}

if [ "$MODE" = "list" ]; then
  echo ""
  echo "TOOLKIT CAPABILITIES"
  last_group=""
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    id="$(printf '%s' "$line" | cut -f1)"
    group="$(printf '%s' "$line" | cut -f2)"
    requires="$(printf '%s' "$line" | cut -f3)"
    summary="$(printf '%s' "$line" | cut -f4)"
    if [ "$group" != "$last_group" ]; then
      echo ""
      echo "$group"
      last_group="$group"
    fi
    mark=""
    [ -f "${SKILLS_DIR}/${id}/SKILL.md" ] && mark=" [installed]"
    printf "  %-12s %s%s\n" "$id" "$summary" "$mark"
    [ -n "$requires" ] && printf "               requires: %s\n" "$requires"
  done < "$CATALOG_TMP"
  echo ""
  echo "Install a subset with: --only id1,id2,... (dependencies are resolved automatically)"
  exit 0
fi

if [ "$MODE" = "only" ]; then
  REQUESTED="$(printf '%s' "$ONLY" | tr ',' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | sed '/^$/d')"
  if [ -z "$REQUESTED" ]; then
    echo "✗ --only needs at least one capability id" >&2
    exit 1
  fi
  RESOLVED=""
  while IFS= read -r id; do
    if ! catalog_has_id "$id"; then
      echo "✗ Unknown capability: ${id}" >&2
      echo "  Run --list to see the valid ids." >&2
      exit 1
    fi
    resolve_id "$id"
  done <<< "$REQUESTED"
  SELECTED="$RESOLVED"
else
  SELECTED="$(printf '%s\n' "${PERSONAL_SKILLS[@]}" | paste -sd, -)"
fi

selected_ids() {
  printf '%s' "$SELECTED" | tr ',' ' '
}

echo ""
echo "→ Installing skills to:    $SKILLS_DIR"
echo "→ Installing templates to: $TEMPLATES_DIR"
echo "→ Installing agents to:    $AGENTS_DIR"

plugin_seen=0
if [ -d "${HOME}/.claude/plugins" ] && grep -Rqs --include='*.json' 'claude-workspace' "${HOME}/.claude/plugins" 2>/dev/null; then
  plugin_seen=1
fi
if [ -f "${HOME}/.claude/settings.json" ] && grep -qs 'claude-workspace@' "${HOME}/.claude/settings.json"; then
  plugin_seen=1
fi
if [ "$plugin_seen" -eq 1 ]; then
  echo ""
  echo "⚠ The claude-workspace plugin appears to be installed under ~/.claude/plugins."
  echo "  Installing the curl set too gives every skill twice (/work and /claude-workspace:work)."
  echo "  Pick one distribution path."
fi

echo ""

mkdir -p "$SKILLS_DIR" "$TEMPLATES_DIR" "$AGENTS_DIR"

count_installed=0
count_unchanged=0
count_backed_up=0
count_failed=0
count_removed=0

backup_path_for() {
  local path="$1"
  local backup="${path}.bak"
  local n=1
  while [ -e "$backup" ]; do
    backup="${path}.bak.${n}"
    n=$((n + 1))
  done
  printf '%s' "$backup"
}

prepare_install_tmp() {
  local dest_path="$1"
  local label="$2"
  local dest_dir

  dest_dir="$(dirname "$dest_path")"
  if ! mkdir -p "$dest_dir"; then
    echo "  ✗ Failed to create ${dest_dir} for ${label}"
    count_failed=$((count_failed + 1))
    return 1
  fi

  # Temp file in the destination directory: the final mv is a same-filesystem
  # rename, so a failed install can never leave a half-written file behind.
  if ! INSTALL_TMP="$(mktemp "${dest_dir}/.install.XXXXXX")"; then
    echo "  ✗ Failed to create a temporary file for ${label}"
    count_failed=$((count_failed + 1))
    return 1
  fi

  return 0
}

install_payload() {
  local tmp="$1"
  local dest_path="$2"
  local label="$3"
  local backup mode backup_made

  INSTALL_TMP="$tmp"

  # mktemp creates 0600; restore the mode curl -o would have produced.
  mode="$(printf '%o' $(( 0666 & ~8#$(umask) )))"
  if ! chmod "$mode" "$tmp"; then
    rm -f "$tmp"
    INSTALL_TMP=""
    echo "  ✗ Failed to set permissions on ${label}"
    count_failed=$((count_failed + 1))
    return 0
  fi

  if [ -f "$dest_path" ] && cmp -s "$tmp" "$dest_path"; then
    rm -f "$tmp"
    INSTALL_TMP=""
    echo "  = ${label} (unchanged)"
    count_unchanged=$((count_unchanged + 1))
    return 0
  fi

  if [ -f "$dest_path" ]; then
    backup="$(backup_path_for "$dest_path")"
    backup_made=0
    # Hard-link the old file instead of moving it away: the final rename then
    # replaces the destination atomically, with no window where it is missing.
    # cp -p covers filesystems without hard links; a backup name that appeared
    # in the meantime is never overwritten.
    if ln -P "$dest_path" "$backup" 2>/dev/null; then
      backup_made=1
    elif [ ! -e "$backup" ]; then
      if cp -p "$dest_path" "$backup"; then
        backup_made=1
      else
        rm -f "$backup"
      fi
    fi
    if [ "$backup_made" -eq 0 ]; then
      rm -f "$tmp"
      INSTALL_TMP=""
      echo "  ✗ Failed to back up ${label}"
      count_failed=$((count_failed + 1))
      return 0
    fi
  fi

  if ! mv "$tmp" "$dest_path"; then
    rm -f "$tmp" "${backup:-}"
    INSTALL_TMP=""
    echo "  ✗ Failed to install ${label}"
    count_failed=$((count_failed + 1))
    return 0
  fi

  if [ -n "${backup:-}" ]; then
    echo "  ⚠ ${label} existed → backed up to $(basename "$backup")"
    count_backed_up=$((count_backed_up + 1))
  fi
  INSTALL_TMP=""
  echo "  ✓ ${label}"
  count_installed=$((count_installed + 1))
}

install_file() {
  local src_url="$1"
  local dest_path="$2"
  local label="$3"
  local tmp

  prepare_install_tmp "$dest_path" "$label" || return 0
  tmp="$INSTALL_TMP"

  if ! curl -fsSL "$src_url" -o "$tmp"; then
    rm -f "$tmp"
    INSTALL_TMP=""
    echo "  ✗ Failed to download ${label}"
    count_failed=$((count_failed + 1))
    return 0
  fi

  install_payload "$tmp" "$dest_path" "$label"
}

install_local_file() {
  local src_path="$1"
  local dest_path="$2"
  local label="$3"
  local tmp

  prepare_install_tmp "$dest_path" "$label" || return 0
  tmp="$INSTALL_TMP"

  if ! cp "$src_path" "$tmp"; then
    rm -f "$tmp"
    INSTALL_TMP=""
    echo "  ✗ Failed to copy ${label}"
    count_failed=$((count_failed + 1))
    return 0
  fi

  install_payload "$tmp" "$dest_path" "$label"
}

# Remove stale (renamed) commands + legacy slash-command files replaced by skills
echo "Cleaning up legacy command files:"
for stale in "${STALE_COMMANDS[@]}"; do
  stale_path="${COMMANDS_DIR}/${stale}.md"
  if [ -f "$stale_path" ]; then
    rm "$stale_path"
    echo "  ✗ /${stale} (renamed, removed)"
    count_removed=$((count_removed + 1))
  fi
done
for skill in $(selected_ids); do
  legacy_path="${COMMANDS_DIR}/${skill}.md"
  if [ -f "$legacy_path" ]; then
    rm "$legacy_path"
    echo "  ✗ /${skill} (legacy command file — replaced by the skill)"
    count_removed=$((count_removed + 1))
  fi
done

echo ""
echo "Skills:"
for skill in $(selected_ids); do
  install_file "${RAW}/skills/${skill}/SKILL.md" "${SKILLS_DIR}/${skill}/SKILL.md" "/${skill}"
done

# The /adopt skill reads its catalog from the same directory.
case ",${SELECTED}," in
  *,adopt,*)
    if [ "$CATALOG_OK" -eq 1 ]; then
      install_local_file "$CATALOG_TMP" "${SKILLS_DIR}/adopt/capabilities.tsv" "adopt/capabilities.tsv"
    else
      echo "  ⚠ adopt installed without its catalog (download failed); re-run to fix."
    fi
    ;;
esac

case ",${SELECTED}," in
  *,scaffold,*)
    echo ""
    echo "Templates:"
    for tpl in "${TEMPLATES[@]}"; do
      install_file "${RAW}/templates/${tpl}" "${TEMPLATES_DIR}/${tpl}" "templates/${tpl}"
    done
    ;;
esac

case ",${SELECTED}," in
  *,code-review,*|*,safe-commit,*|*,safe-push,*)
    echo ""
    echo "Agents:"
    for agent in "${AGENTS[@]}"; do
      install_file "${RAW}/agents/${agent}.md" "${AGENTS_DIR}/${agent}.md" "agent:${agent}"
    done
    ;;
esac

# Record selective adoptions. A failed download is reported by the summary and
# exits non-zero, so do not write a manifest row for a partial run.
if [ "$MODE" = "only" ] && [ "$count_failed" -eq 0 ]; then
  MANIFEST="$HOME/.claude/adopted.tsv"
  if [ ! -f "$MANIFEST" ]; then
    printf 'timestamp\tsource\trequested\tresolved\n' > "$MANIFEST"
  fi
  REQUESTED_LABEL="$(printf '%s\n' "$REQUESTED" | awk '!seen[$0]++' | paste -sd, -)"
  printf '%s\t%s\t%s\t%s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$RAW" "$REQUESTED_LABEL" "$SELECTED" >> "$MANIFEST"
  echo "  ✓ Adoption recorded in $MANIFEST"
fi

case ",${SELECTED}," in
  *,safe-commit,*|*,safe-push,*)
    echo ""
    echo "Review-gate hook (not installed by this script):"
    echo "  bash <(curl -fsSL ${RAW}/bin/install-hooks.sh)"
    echo "  Adds the commit gate + session status to ~/.claude/settings.json (needs jq)."
    ;;
esac

echo ""
if [ $count_failed -eq 0 ]; then
  echo "✅ ${count_installed} installed, ${count_unchanged} unchanged, ${count_backed_up} backed up, ${count_removed} stale removed"
else
  echo "⚠️  ${count_installed} installed, ${count_unchanged} unchanged, ${count_backed_up} backed up, ${count_failed} failed, ${count_removed} stale removed"
  exit 1
fi

if [ "$MODE" = "all" ]; then
  echo ""
  echo "Available now in ANY Claude Code session, any project."
  echo "Each skill works two ways: invoke it manually (/name), or let Claude"
  echo "auto-activate it when your request matches its description."
  echo ""
  echo "  /work         — spec-first task framework"
  echo "  /quick-work   — lite /work for small tasks"
  echo "  /todo         — persistent task tracking (cross-session)"
  echo "  /kanban       — persistent Markdown board for complex work"
  echo "  /issue <num>  — pull a GitHub issue and structure its context"
  echo "  /debug        — hypothesis-driven debugging"
  echo "  /conventions  — scan codebase for style conventions"
  echo "  /architecture — scan codebase structure"
  echo "  /journeys     — Mermaid sequence diagrams of user flows"
  echo "  /explain      — explanation from the foundations up (design before symptom)"
  echo "  /decision     — capture a technical decision with confidence"
  echo "  /code-review  — quality review of staged changes"
  echo "  /safe-commit  — runs /code-review + /security-review + commit"
  echo "  /safe-push    — branch review + push (blocks main without OK)"
  echo "  /pr-feedback  — triage PR review comments before applying them"
  echo "  /scaffold     — pick a template and insert it"
  echo "  /onboard      — joining a new codebase (conventions + architecture + journeys)"
  echo "  /add-repo     — add a repo to a workspace (proposed destination + confirmation)"
  echo "  /isolate      — clean workspace for tests/interviews (prevents context bleed)"
  echo "  /commands     — list installed personal commands"
  echo "  /adopt        — adopt only the capabilities that fit a workspace"
  echo ""
  echo "Templates browseable: ls ~/.claude/templates/"
  echo ""
  echo "Subagents installed (~/.claude/agents/):"
  echo "  code-reviewer — clean-context reviewer with NO write tools;"
  echo "  /code-review delegates to it when available"
  echo ""
else
  echo ""
  echo "Installed capabilities:"
  for skill in $(selected_ids); do
    summary="$(awk -F '\t' -v id="$skill" '$1 == id { print $4; exit }' "$CATALOG_TMP" 2>/dev/null)"
    printf "  /%-12s %s\n" "$skill" "$summary"
  done
  echo ""
  case ",${SELECTED}," in
    *,adopt,*) echo "Catalog:   ~/.claude/skills/adopt/capabilities.tsv" ;;
  esac
  echo "Manifest:  ~/.claude/adopted.tsv"
  echo ""
fi

if [ "$MODE" = "all" ]; then
  # ─── Offer to apply trust-boundary defenses ────────────────────────────────
  # The framework's slash commands (/work, /safe-commit, /safe-push, /debug) rely
  # on Claude Code's AskUserQuestion tool blocking indefinitely for user input.
  # Claude Code v2.1.198-199 broke that assumption silently. To defend against
  # future silent changes, apply explicit config + env var overrides.
  # See docs/FRAMEWORK.md § "Trust boundaries with Claude Code as a dependency".

  echo "─────────────────────────────────────────────────────────────────────────"
  echo "Optional: apply trust-boundary defenses to ~/.claude/settings.json"
  echo ""
  echo "The framework's confirmation gates (/work, /safe-commit, /safe-push, /debug)"
  echo "assume AskUserQuestion blocks until you respond. This applies explicit"
  echo "config to defend against silent changes in Claude Code's default behavior."
  echo ""
  echo "Changes: askUserQuestionTimeout='never', CLAUDE_AFK_TIMEOUT_MS=huge,"
  echo "DISABLE_AUTOUPDATER=1. Backs up existing settings.json first."
  echo "─────────────────────────────────────────────────────────────────────────"

  # Only prompt if we have a TTY (skip in headless CI installs)
  if [ -t 0 ] && [ -t 1 ] && [ -e /dev/tty ]; then
    read -r -p "Apply trust-boundary defenses now? (y/N) " apply_reply < /dev/tty || apply_reply="n"
    case "$apply_reply" in
      [yY]|[yY][eE][sS])
        # Download and run the apply script (idempotent, safe)
        apply_url="${RAW}/bin/apply-trust-defenses.sh"
        tmp_apply="$(mktemp)"
        if curl -fsSL "$apply_url" -o "$tmp_apply"; then
          chmod +x "$tmp_apply"
          "$tmp_apply" --yes
          rm -f "$tmp_apply"
        else
          echo "  ⚠ Failed to download apply-trust-defenses.sh. Skipping."
          echo "  You can run it manually later: bash <(curl -fsSL $apply_url) --yes"
        fi
        ;;
      *)
        echo "  Skipped. Run later with: bash <(curl -fsSL ${RAW}/bin/apply-trust-defenses.sh) --yes"
        ;;
    esac
  else
    echo "  (Non-interactive install detected — skipping. Run manually to apply.)"
  fi
else
  case ",${SELECTED}," in
    *,work,*|*,quick-work,*|*,safe-commit,*|*,safe-push,*|*,debug,*)
      echo ""
      echo "Optional later: trust-boundary defenses for the confirmation gates"
      echo "  bash <(curl -fsSL ${RAW}/bin/apply-trust-defenses.sh) --yes"
      ;;
  esac
fi

echo ""
echo "Verify at any time: bash <(curl -fsSL ${RAW}/bin/verify-claude-config.sh)"
echo ""
echo "To update: re-run this script (same --only list for a subset)."
echo "To uninstall everything: rm -rf ~/.claude/skills/{work,quick-work,todo,kanban,issue,debug,conventions,architecture,journeys,explain,decision,code-review,safe-commit,safe-push,pr-feedback,scaffold,onboard,add-repo,isolate,commands,adopt} ~/.claude/templates/ ~/.claude/agents/code-reviewer.md"
echo ""
