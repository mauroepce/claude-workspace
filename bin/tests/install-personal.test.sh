#!/usr/bin/env bash
# Regression tests for the selective installer (--list / --only).
# Runs against temporary HOMEs and the local checkout via file://.

set -euo pipefail

umask 022

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP_HOME="$(mktemp -d "${TMPDIR:-/tmp}/install-personal-test.XXXXXX")"
trap 'rm -rf "$TMP_HOME"' EXIT

INSTALLER="$REPO_ROOT/bin/install-personal.sh"
export HOME="$TMP_HOME"
export CLAUDE_WORKSPACE_RAW="file://${REPO_ROOT}"
export TEST_REPO_ROOT="$REPO_ROOT"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

run_ok() {
  local log=$1
  shift
  if ! bash "$INSTALLER" "$@" > "$log" 2>&1; then
    cat "$log" >&2
    fail "installer $* exited non-zero"
  fi
}

run_ok_in() {
  local home=$1
  local log=$2
  shift 2
  if ! HOME="$home" bash "$INSTALLER" "$@" > "$log" 2>&1; then
    cat "$log" >&2
    fail "installer $* exited non-zero for HOME=$home"
  fi
}

assert_file() {
  [ -f "$1" ] || fail "expected file: $1"
}

assert_absent() {
  [ ! -e "$1" ] || fail "unexpected path: $1"
}

assert_no_temp_files() {
  local found
  found="$(find "$1" -name '.install.*' -print -quit 2>/dev/null)"
  [ -z "$found" ] || fail "temporary file left behind: $found"
}

file_mode() {
  if stat -c '%a' "$1" >/dev/null 2>&1; then
    stat -c '%a' "$1"
  else
    stat -f '%Lp' "$1"
  fi
}

count_skills() {
  find "$TMP_HOME/.claude/skills" -name SKILL.md 2>/dev/null | wc -l | tr -d ' '
}

# --list is read-only and shows dependencies.
run_ok "$TMP_HOME/list.log" --list
assert_absent "$TMP_HOME/.claude"
grep -q 'kanban' "$TMP_HOME/list.log" || fail "--list does not mention kanban"
grep -q 'requires: todo' "$TMP_HOME/list.log" || fail "--list does not show the kanban dependency"

# --only resolves hard dependencies, records the resolved ids and installs
# files readable by the user (0644 under umask 022, not mktemp's 0600).
run_ok "$TMP_HOME/kanban.log" --only kanban
assert_file "$TMP_HOME/.claude/skills/kanban/SKILL.md"
assert_file "$TMP_HOME/.claude/skills/todo/SKILL.md"
[ "$(count_skills)" = "2" ] || fail "--only kanban installed extra skills"
[ "$(file_mode "$TMP_HOME/.claude/skills/kanban/SKILL.md")" = "644" ] || fail "kanban SKILL.md has the wrong mode"
[ "$(file_mode "$TMP_HOME/.claude/skills/todo/SKILL.md")" = "644" ] || fail "todo SKILL.md has the wrong mode"
grep -q 'plugin appears to be installed' "$TMP_HOME/kanban.log" && fail "plugin warning printed without a plugin"
grep -q $'\tkanban,todo$' "$TMP_HOME/.claude/adopted.tsv" || fail "manifest does not record the resolved ids"

# An identical re-run skips every file, reports it and creates no backup.
run_ok "$TMP_HOME/kanban-again.log" --only kanban
grep -q '= /kanban (unchanged)' "$TMP_HOME/kanban-again.log" || fail "re-run does not report kanban as unchanged"
grep -q '= /todo (unchanged)' "$TMP_HOME/kanban-again.log" || fail "re-run does not report todo as unchanged"
grep -q '✅ 0 installed, 2 unchanged' "$TMP_HOME/kanban-again.log" || fail "re-run summary counts are wrong"
assert_absent "$TMP_HOME/.claude/skills/kanban/SKILL.md.bak"
assert_absent "$TMP_HOME/.claude/skills/todo/SKILL.md.bak"
[ "$(grep -c $'\tkanban,todo$' "$TMP_HOME/.claude/adopted.tsv")" = "2" ] || fail "manifest row missing for the second run"

# A modified file is backed up; the next change gets the next free suffix and
# every backup keeps the old content, not the freshly installed one.
echo "FIRST_LOCAL_CHANGE" >> "$TMP_HOME/.claude/skills/kanban/SKILL.md"
run_ok "$TMP_HOME/kanban-changed.log" --only kanban
assert_file "$TMP_HOME/.claude/skills/kanban/SKILL.md.bak"
grep -q 'FIRST_LOCAL_CHANGE' "$TMP_HOME/.claude/skills/kanban/SKILL.md.bak" || fail "backup does not hold the old content"
grep -q 'FIRST_LOCAL_CHANGE' "$TMP_HOME/.claude/skills/kanban/SKILL.md" && fail "installed file kept the customized content"
echo "SECOND_LOCAL_CHANGE" >> "$TMP_HOME/.claude/skills/kanban/SKILL.md"
run_ok "$TMP_HOME/kanban-changed-2.log" --only kanban
assert_file "$TMP_HOME/.claude/skills/kanban/SKILL.md.bak.1"
grep -q 'SECOND_LOCAL_CHANGE' "$TMP_HOME/.claude/skills/kanban/SKILL.md.bak.1" || fail "second backup does not hold the old content"
grep -q 'FIRST_LOCAL_CHANGE' "$TMP_HOME/.claude/skills/kanban/SKILL.md.bak" || fail "first backup was overwritten"
grep -q 'SECOND_LOCAL_CHANGE' "$TMP_HOME/.claude/skills/kanban/SKILL.md" && fail "installed file kept the second customization"

# Without hard links, the cp fallback still backs up the old content.
CP_HOME="$TMP_HOME/cp-home"
run_ok_in "$CP_HOME" "$TMP_HOME/cp-install.log" --only todo
echo "CP_FALLBACK_CHANGE" >> "$CP_HOME/.claude/skills/todo/SKILL.md"
LN_SHIM="$TMP_HOME/ln-shim"
mkdir -p "$LN_SHIM"
printf '#!/usr/bin/env bash\nexit 1\n' > "$LN_SHIM/ln"
chmod +x "$LN_SHIM/ln"
if ! HOME="$CP_HOME" PATH="$LN_SHIM:$PATH" bash "$INSTALLER" --only todo > "$TMP_HOME/cp-fallback.log" 2>&1; then
  cat "$TMP_HOME/cp-fallback.log" >&2
  fail "installer failed when hard links were unavailable"
fi
assert_file "$CP_HOME/.claude/skills/todo/SKILL.md.bak"
grep -q 'CP_FALLBACK_CHANGE' "$CP_HOME/.claude/skills/todo/SKILL.md.bak" || fail "cp fallback backup does not hold the old content"
grep -q 'CP_FALLBACK_CHANGE' "$CP_HOME/.claude/skills/todo/SKILL.md" && fail "cp fallback kept the customized content"
grep -q 'backed up to' "$TMP_HOME/cp-fallback.log" || fail "cp fallback backup is not reported"

# If both hard links and the copy fail, the original stays intact and nothing
# is left behind.
FAIL_HOME="$TMP_HOME/backup-fail-home"
run_ok_in "$FAIL_HOME" "$TMP_HOME/backup-fail-install.log" --only todo
echo "NO_BACKUP_CHANGE" >> "$FAIL_HOME/.claude/skills/todo/SKILL.md"
cp "$FAIL_HOME/.claude/skills/todo/SKILL.md" "$TMP_HOME/backup-fail-expected"
FAIL_SHIM="$TMP_HOME/fail-shim"
mkdir -p "$FAIL_SHIM"
printf '#!/usr/bin/env bash\nexit 1\n' > "$FAIL_SHIM/ln"
printf '#!/usr/bin/env bash\nexit 1\n' > "$FAIL_SHIM/cp"
chmod +x "$FAIL_SHIM/ln" "$FAIL_SHIM/cp"
if HOME="$FAIL_HOME" PATH="$FAIL_SHIM:$PATH" bash "$INSTALLER" --only todo > "$TMP_HOME/backup-fail.log" 2>&1; then
  fail "failed backup did not fail the run"
fi
grep -q 'Failed to back up /todo' "$TMP_HOME/backup-fail.log" || fail "backup failure is not reported"
cmp -s "$FAIL_HOME/.claude/skills/todo/SKILL.md" "$TMP_HOME/backup-fail-expected" || fail "backup failure changed the installed file"
assert_absent "$FAIL_HOME/.claude/skills/todo/SKILL.md.bak"
[ "$(grep -c $'\ttodo$' "$FAIL_HOME/.claude/adopted.tsv")" = "1" ] || fail "backup failure wrote a manifest row"
assert_no_temp_files "$FAIL_HOME"

# --only adopt installs the catalog next to the skill, with normal modes.
run_ok "$TMP_HOME/adopt.log" --only adopt
assert_file "$TMP_HOME/.claude/skills/adopt/SKILL.md"
assert_file "$TMP_HOME/.claude/skills/adopt/capabilities.tsv"
[ "$(file_mode "$TMP_HOME/.claude/skills/adopt/SKILL.md")" = "644" ] || fail "adopt SKILL.md has the wrong mode"
[ "$(file_mode "$TMP_HOME/.claude/skills/adopt/capabilities.tsv")" = "644" ] || fail "adopt catalog has the wrong mode"
grep -q $'\tadopt$' "$TMP_HOME/.claude/adopted.tsv" || fail "manifest does not record adopt"

# Modes follow the umask in both directions.
UMASK_HOME="$TMP_HOME/umask-077-home"
if ! ( umask 077; HOME="$UMASK_HOME" bash "$INSTALLER" --only todo > "$TMP_HOME/umask-077.log" 2>&1 ); then
  cat "$TMP_HOME/umask-077.log" >&2
  fail "installer failed under umask 077"
fi
[ "$(file_mode "$UMASK_HOME/.claude/skills/todo/SKILL.md")" = "600" ] || fail "umask 077 did not produce mode 600"
UMASK_HOME="$TMP_HOME/umask-002-home"
if ! ( umask 002; HOME="$UMASK_HOME" bash "$INSTALLER" --only todo > "$TMP_HOME/umask-002.log" 2>&1 ); then
  cat "$TMP_HOME/umask-002.log" >&2
  fail "installer failed under umask 002"
fi
[ "$(file_mode "$UMASK_HOME/.claude/skills/todo/SKILL.md")" = "664" ] || fail "umask 002 did not produce mode 664"

# Review-gate selections pull the code-reviewer agent and print the hook note.
run_ok "$TMP_HOME/safe.log" --only safe-commit
assert_file "$TMP_HOME/.claude/skills/safe-commit/SKILL.md"
assert_file "$TMP_HOME/.claude/skills/code-review/SKILL.md"
assert_file "$TMP_HOME/.claude/agents/code-reviewer.md"
grep -q 'Review-gate hook' "$TMP_HOME/safe.log" || fail "safe-commit does not print the hooks note"

# pr-feedback has no hard dependencies and needs no agent or hook note.
PR_HOME="$TMP_HOME/pr-feedback-home"
if ! HOME="$PR_HOME" bash "$INSTALLER" --only pr-feedback > "$TMP_HOME/pr-feedback.log" 2>&1; then
  cat "$TMP_HOME/pr-feedback.log" >&2
  fail "--only pr-feedback failed"
fi
assert_file "$PR_HOME/.claude/skills/pr-feedback/SKILL.md"
[ "$(find "$PR_HOME/.claude/skills" -name SKILL.md | wc -l | tr -d ' ')" = "1" ] || fail "--only pr-feedback installed extra skills"
assert_absent "$PR_HOME/.claude/agents/code-reviewer.md"
if grep -q 'Review-gate hook' "$TMP_HOME/pr-feedback.log"; then
  fail "pr-feedback printed the review-gate hook note"
fi

# Unknown ids fail before installing anything.
if bash "$INSTALLER" --only nope > "$TMP_HOME/nope.log" 2>&1; then
  fail "unknown id was accepted"
fi
grep -q 'Unknown capability: nope' "$TMP_HOME/nope.log" || fail "unknown id error is unclear"

# A failed download keeps the installed file intact, creates no backup and
# writes no manifest row. The curl shim fails only for /todo's SKILL.md.
DL_HOME="$TMP_HOME/dl-home"
run_ok_in "$DL_HOME" "$TMP_HOME/dl-install.log" --only todo
echo "local change" >> "$DL_HOME/.claude/skills/todo/SKILL.md"
cp "$DL_HOME/.claude/skills/todo/SKILL.md" "$TMP_HOME/dl-expected"
CURL_SHIM="$TMP_HOME/curl-shim"
mkdir -p "$CURL_SHIM"
cat > "$CURL_SHIM/curl" <<'EOF'
#!/usr/bin/env bash
out=""
url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
case "$url" in
  */skills/todo/SKILL.md) exit 22 ;;
esac
path="${url#file://${TEST_REPO_ROOT}}"
[ -f "${TEST_REPO_ROOT}${path}" ] || exit 22
cp "${TEST_REPO_ROOT}${path}" "$out"
EOF
chmod +x "$CURL_SHIM/curl"
if HOME="$DL_HOME" PATH="$CURL_SHIM:$PATH" bash "$INSTALLER" --only todo > "$TMP_HOME/dl-fail.log" 2>&1; then
  fail "failed download did not fail the run"
fi
grep -q 'Failed to download /todo' "$TMP_HOME/dl-fail.log" || fail "failed download is not reported"
cmp -s "$DL_HOME/.claude/skills/todo/SKILL.md" "$TMP_HOME/dl-expected" || fail "failed download changed the installed file"
assert_absent "$DL_HOME/.claude/skills/todo/SKILL.md.bak"
[ "$(grep -c $'\ttodo$' "$DL_HOME/.claude/adopted.tsv")" = "1" ] || fail "failed download wrote a manifest row"
assert_no_temp_files "$DL_HOME"

# A failed final move leaves the original in place and removes the redundant
# backup, since the destination was never moved away.
MV_HOME="$TMP_HOME/mv-home"
run_ok_in "$MV_HOME" "$TMP_HOME/mv-install.log" --only todo
echo "local change" >> "$MV_HOME/.claude/skills/todo/SKILL.md"
cp "$MV_HOME/.claude/skills/todo/SKILL.md" "$TMP_HOME/mv-expected"
REAL_MV="$(command -v mv)"
MV_SHIM="$TMP_HOME/mv-shim"
mkdir -p "$MV_SHIM"
cat > "$MV_SHIM/mv" <<EOF
#!/usr/bin/env bash
case "\$1" in
  *.install.*) exit 1 ;;
esac
exec "$REAL_MV" "\$@"
EOF
chmod +x "$MV_SHIM/mv"
if HOME="$MV_HOME" PATH="$MV_SHIM:$PATH" bash "$INSTALLER" --only todo > "$TMP_HOME/mv-fail.log" 2>&1; then
  fail "failed move did not fail the run"
fi
grep -q 'Failed to install /todo' "$TMP_HOME/mv-fail.log" || fail "failed move is not reported"
cmp -s "$MV_HOME/.claude/skills/todo/SKILL.md" "$TMP_HOME/mv-expected" || fail "failed move did not leave the original file in place"
assert_absent "$MV_HOME/.claude/skills/todo/SKILL.md.bak"
[ "$(grep -c $'\ttodo$' "$MV_HOME/.claude/adopted.tsv")" = "1" ] || fail "failed move wrote a manifest row"
assert_no_temp_files "$MV_HOME"

# A destination directory that cannot be created fails that file, not the run
# as a whole, and leaves no temp files behind.
MK_HOME="$TMP_HOME/mkdir-home"
mkdir -p "$MK_HOME/.claude/skills"
printf 'not a directory\n' > "$MK_HOME/.claude/skills/todo"
if HOME="$MK_HOME" bash "$INSTALLER" --only todo > "$TMP_HOME/mkdir-fail.log" 2>&1; then
  fail "blocked destination directory did not fail the run"
fi
grep -q 'Failed to create' "$TMP_HOME/mkdir-fail.log" || fail "mkdir failure is not reported"
[ -f "$MK_HOME/.claude/skills/todo" ] || fail "mkdir failure removed the blocking file"
assert_no_temp_files "$MK_HOME"

# A plugin install under ~/.claude/plugins triggers the duplicate warning.
mkdir -p "$TMP_HOME/.claude/plugins/demo"
printf '{"name":"claude-workspace"}\n' > "$TMP_HOME/.claude/plugins/demo/plugin.json"
run_ok "$TMP_HOME/plugin.log" --only adopt
grep -q 'plugin appears to be installed' "$TMP_HOME/plugin.log" || fail "plugin duplicate warning missing"

# A plugin enabled in settings.json triggers the same warning.
SET_HOME="$TMP_HOME/settings-home"
mkdir -p "$SET_HOME/.claude"
printf '{"enabledPlugins":{"claude-workspace@demo":true}}\n' > "$SET_HOME/.claude/settings.json"
run_ok_in "$SET_HOME" "$TMP_HOME/settings.log" --only todo
grep -q 'plugin appears to be installed' "$TMP_HOME/settings.log" || fail "settings.json plugin warning missing"

assert_no_temp_files "$TMP_HOME"

echo "PASS: --list, dependencies, unchanged skips, modes/umask, backup content/fallback, catalog, agent, manifest, unknown ids, failed download, failed move, mkdir failure and plugin warnings"
