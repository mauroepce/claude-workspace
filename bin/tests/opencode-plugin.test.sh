#!/usr/bin/env bash
# Regression tests for the opt-in OpenCode lifecycle plugin.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

if ! command -v node >/dev/null 2>&1; then
  echo "FAIL: Node.js 18.13 or newer is required for OpenCode plugin tests" >&2
  exit 1
fi

node --test "$REPO_ROOT/opencode/tests/claude-workspace.test.js"
