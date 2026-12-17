#!/usr/bin/env bash
# Sanity check for skills/*/SKILL.md files.
# Verifies frontmatter is well-formed and required fields exist.
#
# Usage:
#   bin/validate-commands.sh
#
# Exits 0 if all skills are valid, 1 if any fails.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILLS_DIR="${REPO_ROOT}/skills"

if [ ! -d "$SKILLS_DIR" ]; then
  echo "✗ skills/ not found"
  exit 1
fi

errors=0
warnings=0
checked=0

echo ""
echo "→ Validating skills/ in $REPO_ROOT"
echo ""

for skill_dir in "$SKILLS_DIR"/*/; do
  skill_name="$(basename "$skill_dir")"
  skill_file="${skill_dir}SKILL.md"
  checked=$((checked + 1))

  # Check 0: SKILL.md exists in the skill directory
  if [ ! -f "$skill_file" ]; then
    echo "  ✗ /${skill_name}: skills/${skill_name}/ has no SKILL.md"
    errors=$((errors + 1))
    continue
  fi

  # Check 1: starts with frontmatter delimiter
  if ! head -1 "$skill_file" | grep -q "^---$"; then
    echo "  ✗ /${skill_name}: missing opening frontmatter (---)"
    errors=$((errors + 1))
    continue
  fi

  # Check 2: has closing frontmatter delimiter within first 10 lines
  if ! head -10 "$skill_file" | tail -n +2 | grep -q "^---$"; then
    echo "  ✗ /${skill_name}: missing closing frontmatter (---)"
    errors=$((errors + 1))
    continue
  fi

  # Check 3: has description: field in frontmatter (drives auto-invocation)
  if ! head -10 "$skill_file" | grep -q "^description:"; then
    echo "  ✗ /${skill_name}: missing 'description:' field in frontmatter"
    errors=$((errors + 1))
    continue
  fi

  # Check 4: description is not empty
  desc_line=$(head -10 "$skill_file" | grep "^description:" | head -1)
  desc_content=$(echo "$desc_line" | sed 's/^description://' | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')
  if [ -z "$desc_content" ]; then
    echo "  ✗ /${skill_name}: 'description:' field is empty"
    errors=$((errors + 1))
    continue
  fi

  # Check 4b: name: field matches the directory. GitHub Copilot requires it
  # (a missing name silently fails to load); Claude Code and OpenCode fall back
  # to the directory name, so this is also what keeps the three harnesses aligned.
  name_line=$(head -10 "$skill_file" | grep "^name:" | head -1 || true)
  if [ -z "$name_line" ]; then
    echo "ERROR: /${skill_name}: missing 'name:' field (required by GitHub Copilot)"
    errors=$((errors + 1))
    continue
  fi
  name_value=$(echo "$name_line" | sed 's/^name://' | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')
  case "$name_value" in
    \"*\") name_value=${name_value#\"}; name_value=${name_value%\"} ;;
    \'*\') name_value=${name_value#\'}; name_value=${name_value%\'} ;;
  esac
  if [ "$name_value" != "$skill_name" ]; then
    echo "ERROR: /${skill_name}: name '${name_value}' does not match the directory"
    errors=$((errors + 1))
    continue
  fi

  # Check 5: description length is reasonable (not too short, not too long)
  desc_length=${#desc_content}
  if [ $desc_length -lt 30 ]; then
    echo "  ⚠ /${skill_name}: description very short (${desc_length} chars, expected ≥30)"
    warnings=$((warnings + 1))
  fi
  if [ $desc_length -gt 500 ]; then
    echo "  ⚠ /${skill_name}: description very long (${desc_length} chars, expected ≤500)"
    warnings=$((warnings + 1))
  fi

  # Find the line number of the closing frontmatter delimiter (second "---")
  fm_close_line=$(awk '/^---$/{count++; if(count==2){print NR; exit}}' "$skill_file")
  if [ -z "$fm_close_line" ]; then
    fm_close_line=10
  fi
  body_start=$((fm_close_line + 1))

  # Check 6: has at least one H1 header in the body (after frontmatter)
  # Process substitution, not a pipe: under `set -o pipefail`, `grep -q` exits on
  # the first match, `tail` then dies of SIGPIPE, and the pipeline reports 141 —
  # a false failure that only appears once a file outgrows the pipe buffer.
  if ! grep -q "^# " <(tail -n +"$body_start" "$skill_file"); then
    echo "  ⚠ /${skill_name}: no H1 header found in body"
    warnings=$((warnings + 1))
  fi

  # Check 7: skill name in body matches directory name
  if ! grep -q "/${skill_name}" <(tail -n +"$body_start" "$skill_file"); then
    echo "  ⚠ /${skill_name}: skill name '/${skill_name}' not referenced in body"
    warnings=$((warnings + 1))
  fi

  if [ $errors -eq 0 ] && [ $warnings -eq 0 ]; then
    echo "  ✓ /${skill_name}"
  fi
done

echo ""

# Check 8: install-personal.sh references all skills
INSTALL_SCRIPT="${REPO_ROOT}/bin/install-personal.sh"
if [ -f "$INSTALL_SCRIPT" ]; then
  echo "→ Cross-check with install-personal.sh"
  for skill_dir in "$SKILLS_DIR"/*/; do
    skill_name="$(basename "$skill_dir")"
    if ! grep -q "\"${skill_name}\"" "$INSTALL_SCRIPT"; then
      echo "  ⚠ /${skill_name}: skill exists but NOT in PERSONAL_SKILLS array of install script"
      warnings=$((warnings + 1))
    fi
  done

  # Reverse: PERSONAL_SKILLS array lists skills that don't have files
  # Extract only from the PERSONAL_SKILLS=( ... ) block, not STALE_COMMANDS or TEMPLATES.
  script_skills=$(awk '
    /^PERSONAL_SKILLS=\(/{flag=1; next}
    /^\)/{if(flag) {flag=0; exit}}
    flag && /^[[:space:]]*"/ {gsub(/[[:space:]"]/, ""); print}
  ' "$INSTALL_SCRIPT")

  while IFS= read -r script_skill; do
    [ -z "$script_skill" ] && continue
    if [ ! -f "${SKILLS_DIR}/${script_skill}/SKILL.md" ]; then
      echo "  ✗ /${script_skill}: listed in PERSONAL_SKILLS but skills/${script_skill}/SKILL.md is missing"
      errors=$((errors + 1))
    fi
  done <<< "$script_skills"
fi

# Check 9: capability catalog (skills/adopt/capabilities.tsv)
CATALOG="${SKILLS_DIR}/adopt/capabilities.tsv"
if [ -f "$CATALOG" ]; then
  echo "→ Cross-check with skills/adopt/capabilities.tsv"
  catalog_ids=$(awk -F '\t' '$1 !~ /^#/ && $1 != "" { print $1 }' "$CATALOG" | sort)
  catalog_dupes=$(printf '%s\n' "$catalog_ids" | uniq -d)
  if [ -n "$catalog_dupes" ]; then
    echo "  ✗ catalog: duplicate ids: $(printf '%s\n' "$catalog_dupes" | paste -sd, -)"
    errors=$((errors + 1))
  fi

  while IFS= read -r catalog_id; do
    [ -z "$catalog_id" ] && continue
    if [ ! -f "${SKILLS_DIR}/${catalog_id}/SKILL.md" ]; then
      echo "  ✗ catalog: '${catalog_id}' has no skills/${catalog_id}/SKILL.md"
      errors=$((errors + 1))
    fi
  done <<< "$catalog_ids"

  for skill_dir in "$SKILLS_DIR"/*/; do
    skill_name="$(basename "$skill_dir")"
    if ! grep -qxF "$skill_name" <<< "$catalog_ids"; then
      echo "  ✗ catalog: skills/${skill_name}/ is missing from capabilities.tsv"
      errors=$((errors + 1))
    fi
  done

  while IFS= read -r catalog_line; do
    case "$catalog_line" in ''|'#'*) continue ;; esac
    catalog_id="$(printf '%s' "$catalog_line" | cut -f1)"
    catalog_group="$(printf '%s' "$catalog_line" | cut -f2)"
    catalog_reqs="$(printf '%s' "$catalog_line" | cut -f3)"
    catalog_summary="$(printf '%s' "$catalog_line" | cut -f4)"
    catalog_fields="$(printf '%s' "$catalog_line" | awk -F '\t' '{ print NF }')"
    if [ "$catalog_fields" -ne 4 ]; then
      echo "  ✗ catalog: '${catalog_id}' has ${catalog_fields} fields (expected 4: id, group, requires, summary)"
      errors=$((errors + 1))
      continue
    fi
    if [ -z "$catalog_group" ] || [ -z "$catalog_summary" ]; then
      echo "  ✗ catalog: '${catalog_id}' has an empty group or summary"
      errors=$((errors + 1))
    fi
    [ -z "$catalog_reqs" ] && continue
    saved_ifs="$IFS"
    IFS=','
    for catalog_req in $catalog_reqs; do
      [ -z "$catalog_req" ] && continue
      if [ "$catalog_req" = "$catalog_id" ]; then
        echo "  ✗ catalog: '${catalog_id}' depends on itself"
        errors=$((errors + 1))
        continue
      fi
      if ! grep -qxF "$catalog_req" <<< "$catalog_ids"; then
        echo "  ✗ catalog: '${catalog_id}' requires unknown '${catalog_req}'"
        errors=$((errors + 1))
      fi
    done
    IFS="$saved_ifs"
  done < "$CATALOG"

  script_skills_sorted=$(printf '%s\n' "${script_skills:-}" | sed '/^$/d' | sort)
  if [ "$script_skills_sorted" != "$catalog_ids" ]; then
    echo "  ✗ catalog and PERSONAL_SKILLS differ:"
    diff <(printf '%s\n' "$catalog_ids") <(printf '%s\n' "$script_skills_sorted") | sed 's/^/    /' || true
    errors=$((errors + 1))
  fi
else
  echo "  ✗ skills/adopt/capabilities.tsv is missing"
  errors=$((errors + 1))
fi

run_suite() {
  local suite_name=$1 suite_script=$2
  if [ -f "$suite_script" ]; then
    echo "Testing $suite_name"
    if ! bash "$suite_script"; then
      echo "ERROR: $suite_name tests failed"
      errors=$((errors + 1))
    fi
  else
    echo "ERROR: $suite_name test script is missing"
    errors=$((errors + 1))
  fi
}

# Run behavior regression suites from source checkouts.
run_suite "/add-repo URL normalization" "${SKILLS_DIR}/add-repo/tests/normalize-git-url.test.sh"
run_suite "recursive workspace discovery" "${SKILLS_DIR}/onboard/tests/discover-repos.test.sh"
run_suite "selective installer" "${REPO_ROOT}/bin/tests/install-personal.test.sh"
run_suite "OpenCode lifecycle plugin" "${REPO_ROOT}/bin/tests/opencode-plugin.test.sh"

echo ""
echo "Summary: ${checked} skills checked, ${errors} errors, ${warnings} warnings"

if [ $errors -gt 0 ]; then
  exit 1
fi

exit 0
