# Spec: Provide OpenCode equivalents for the toolkit's lifecycle hooks
Date: 2026-12-17
Status: done

## Why now

Issue #7 includes documenting OpenCode setup and verification. OpenCode v2.2.5 exposes a plugin lifecycle API rather than Claude Code's shell-hook contract, so the existing documentation incorrectly says the commit gate is not portable and omits the other lifecycle equivalents.

## Changes / does NOT change

- Add an opt-in OpenCode plugin for the reviewed-diff commit gate, focused-task context, post-edit self-check, and idle handoff reminders.
- Document plugin installation and which guarantees are deterministic versus prompt-level.
- Add regression tests and wire them into `bin/validate-commands.sh`.
- Keep Claude Code hooks and Copilot capability statements unchanged; do not install or activate a plugin in the user's global OpenCode configuration.
- The separate PR-review presentation is outside this repository and is not included in this PR.

## Success criteria

- The plugin uses hooks verified against installed OpenCode v2.2.5.
- Commit tests prove missing and stale receipts block matching commits, while unrelated commands and uninspectable repositories fail open.
- Context, post-edit, and idle reminder behavior have regression coverage.
- `bin/validate-commands.sh`, syntax checks, and whitespace checks pass.

## Implementation plan

1. Add a standalone OpenCode plugin using the verified v2.2.5 hook APIs.
2. Add Node regression tests and include them in the existing validation suite.
3. Document install, behavior, fail-open limits, and harness differences.
4. Run the full validator and an isolated OpenCode plugin-loading smoke test.

First functional slice: confirm the plugin loads from an isolated OpenCode config and that setup registers all four callbacks against the v2.2.5-shaped test context; then lock the behavior down with regression tests.

## Failure modes

- API or payload drift could prevent plugin loading; pin the documented baseline and test hook registration behavior.
- Commit detection could miss common shell forms or block unrelated commands; cover target-directory resolution and fail-open cases.
- Lifecycle prompts could repeat or unexpectedly resume work; deduplicate idle reminders and queue them with resume disabled.

## OpenCode v2.2.5 verification evidence

- Installed CLI reported `opencode v2.2.5`.
- Hook payloads and APIs were checked against `@opencode/plugin@2.2.5`: `dist/promise/permission.d.ts` (`PermissionEvaluation`), `dist/promise/tool.d.ts` (`execute.after`), and `dist/promise/session.d.ts` (`SessionContext`, `SessionIdle`, hook names). System-part shape was checked in `@opencode/ai@2.2.5` `dist/schema/messages.d.ts`; synthetic delivery and `resume` were checked in `@opencode/client@2.2.5` `dist/promise/generated/types.d.ts` (`SessionSyntheticInput`).
- A plugin copied into an isolated `~/.config/opencode/plugins/` was discovered at startup (`loading plugin` log). The run then reached the model request and stopped because the isolated OpenCode account had exhausted free usage; this was not a full provider-backed lifecycle test. Hook behavior is covered locally by the regression suite with real temporary Git repositories and a fake plugin context.
