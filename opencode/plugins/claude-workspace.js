import { spawnSync } from "node:child_process"
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs"
import { homedir } from "node:os"
import { join, resolve } from "node:path"

const SHELL_PATH = String.raw`(?:"[^"]+"|'[^']+'|\S+)`
const GIT_GLOBAL_OPTIONS = String.raw`(?:\s+(?:-C\s+${SHELL_PATH}|-c\s+${SHELL_PATH}))*`
const GIT_PREFIX = String.raw`(?:^|[;&|()\n]\s*)(?:(?:[A-Za-z_][\w]*=(?:"[^"]*"|'[^']*'|\S+)|env|sudo)\s+)*git(?=\s)`
const GIT_COMMIT = new RegExp(String.raw`${GIT_PREFIX}${GIT_GLOBAL_OPTIONS}\s+commit(?=\s|$)`)
const GIT_INDEX_MUTATION = new RegExp(
  String.raw`${GIT_PREFIX}${GIT_GLOBAL_OPTIONS}\s+(?:add|reset|update-index)(?=\s|$)|${GIT_PREFIX}${GIT_GLOBAL_OPTIONS}\s+apply\s+[^;&|]*--cached\b|${GIT_PREFIX}${GIT_GLOBAL_OPTIONS}\s+stash\s+(?:apply|pop)\b`,
)
const EDIT_TOOLS = new Set(["edit", "write", "apply_patch", "patch"])
const STATUS_MARKER = "[claude-workspace /todo]"
const COMMIT_FLAGS_WITH_VALUE = new Set([
  "-m", "--message", "-F", "--file", "-C", "--reuse-message", "-c", "--reedit-message",
  "--author", "--date", "--cleanup", "--trailer", "--fixup", "--squash", "-t", "--template",
])
const COMMIT_FLAGS_WITHOUT_VALUE = new Set([
  "--amend", "--allow-empty", "--allow-empty-message", "--reset-author", "--no-edit", "-e", "--edit",
  "--no-verify", "--verify", "-n", "--signoff", "-s", "--no-signoff", "--no-post-rewrite",
  "--no-gpg-sign", "--quiet", "-q", "--verbose", "-v", "--no-verbose", "--dry-run", "--status",
  "--no-status", "--short", "--porcelain", "--branch", "--no-branch",
])
const UNSAFE_COMMIT_FLAGS = new Set([
  "-a", "--all", "-i", "--include", "-o", "--only", "-p", "--patch", "--interactive", "--pathspec-from-file",
])
const focusedTaskFileCache = new Map()
const POST_EDIT_REMINDER =
  "Verify the edit you just made is correct: check for syntax errors, missing imports, broken references, or logic that contradicts the surrounding code in the changed file. If you find an issue, fix it now and say so briefly. If it is clean, continue without commenting."

function unquote(path) {
  return path.replace(/^(?:"([\s\S]*)"|'([\s\S]*)')$/, (_, doubleQuoted, singleQuoted) => doubleQuoted ?? singleQuoted)
}

function expandHome(path) {
  return path.replace(/^~(?=\/|$)/, homedir())
}

function findGitCommit(command) {
  return GIT_COMMIT.exec(command)
}

export function targetDir(command, base, commitMatch = findGitCommit(command)) {
  if (!commitMatch) return base

  const end = commitMatch.index + commitMatch[0].length
  const beforeCommit = command.slice(0, end)
  let cwd = base
  const cdCommands = new RegExp(String.raw`(?:^|[;&|()\n'"]\s*)cd\s+(${SHELL_PATH})\s*(?=(?:&&|;|\||\)|\n|$))`, "g")
  for (const match of beforeCommit.matchAll(cdCommands)) {
    cwd = resolve(cwd, expandHome(unquote(match[1])))
  }

  const gitStart = commitMatch.index + commitMatch[0].lastIndexOf("git")
  const gitCommand = command.slice(gitStart, end)
  const gitDirectories = new RegExp(String.raw`(?:^|\s)-C\s+(${SHELL_PATH})`, "g")
  for (const match of gitCommand.matchAll(gitDirectories)) {
    cwd = resolve(cwd, expandHome(unquote(match[1])))
  }
  return cwd
}

function runGit(args, cwd, input) {
  const result = spawnSync("git", args, { cwd, input })
  if (result.error || result.status !== 0) return undefined
  return result.stdout
}

function hashGitObject(cwd, contents) {
  const output = runGit(["hash-object", "--stdin"], cwd, contents)
  return output?.toString("utf8").trim()
}

function readFocusedTaskFile(path) {
  try {
    const stat = statSync(path, { bigint: true })
    const signature = `${stat.mtimeNs}:${stat.size}`
    const cached = focusedTaskFileCache.get(path)
    if (cached?.signature === signature) return cached.content

    const content = readFileSync(path, "utf8")
    focusedTaskFileCache.set(path, { signature, content })
    if (focusedTaskFileCache.size > 128) focusedTaskFileCache.delete(focusedTaskFileCache.keys().next().value)
    return content
  } catch {
    return undefined
  }
}

function shellWordsUntilOperator(source) {
  const words = []
  let word = ""
  let quote
  let escaped = false

  for (const char of source) {
    if (escaped) {
      word += char
      escaped = false
      continue
    }
    if (char === "\\" && quote !== "'") {
      escaped = true
      continue
    }
    if (quote) {
      if (char === quote) quote = undefined
      else word += char
      continue
    }
    if (char === "'" || char === '"') {
      quote = char
      continue
    }
    if (/[;&|()\n]/.test(char)) break
    if (/\s/.test(char)) {
      if (word) words.push(word)
      word = ""
      continue
    }
    word += char
  }
  if (word) words.push(word)
  return words
}

function hasUnsafeCommitMode(command, commitMatch) {
  const commitIndex = commitMatch.index + commitMatch[0].lastIndexOf("commit") + "commit".length
  const args = shellWordsUntilOperator(command.slice(commitIndex))

  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index]
    const attachedValueOption = /^-(?:m|F|C|c|t).+$/.test(arg)
    const stagesAllShortOption = /^-[a-zA-Z]+$/.test(arg) && arg.length > 2 && arg.slice(1).includes("a") && !attachedValueOption
    if (arg === "--" || UNSAFE_COMMIT_FLAGS.has(arg) || stagesAllShortOption) {
      return true
    }
    if (arg === "--gpg-sign" || arg === "-S" || /^-S.+$/.test(arg)) continue
    if (COMMIT_FLAGS_WITH_VALUE.has(arg)) {
      if (!args[index + 1]) return true
      index += 1
      continue
    }
    if (arg.startsWith("--gpg-sign=")) continue
    if (/^-(?:m|F|C|c|t)=?.+$/.test(arg)) continue
    if (arg.startsWith("--")) {
      const option = arg.includes("=") ? arg.slice(0, arg.indexOf("=")) : arg
      if (
        COMMIT_FLAGS_WITHOUT_VALUE.has(option) ||
        COMMIT_FLAGS_WITH_VALUE.has(option)
      ) {
        if (COMMIT_FLAGS_WITH_VALUE.has(option) && !arg.includes("=")) {
          if (!args[index + 1]) return true
          index += 1
        }
        continue
      }
      return true
    }
    if (arg.startsWith("-")) {
      if (arg === "-S") continue
      return true
    }
    // A positional argument is a commit pathspec, not covered by the staged receipt.
    return true
  }
  return false
}

function changedPaths(root) {
  const output = runGit(["status", "--porcelain=v1", "-z", "--untracked-files=normal"], root)
  if (!output) return new Set()

  const entries = output.toString("utf8").split("\0")
  const paths = new Set()
  for (let index = 0; index < entries.length; index += 1) {
    const entry = entries[index]
    if (!entry) continue
    const state = entry.slice(0, 2)
    paths.add(entry.slice(3))
    if (state.includes("R") || state.includes("C")) index += 1
  }
  return paths
}

// Returns the gate message when a matching commit must be denied, otherwise undefined.
export function checkCommit(command, base) {
  const commitMatch = findGitCommit(command)
  if (!commitMatch) return undefined

  try {
    const cwd = targetDir(command, base, commitMatch)
    const repoRootBuffer = runGit(["rev-parse", "--show-toplevel"], cwd)
    const repoRoot = repoRootBuffer?.toString("utf8").replace(/\r?\n$/, "")
    if (!repoRoot) return undefined

    if (GIT_INDEX_MUTATION.test(command.slice(0, commitMatch.index))) {
      return [
        "COMMIT GATE: this command stages or changes the Git index before committing.",
        "Stage the exact changes in a separate command, run /code-review, then retry git commit.",
      ].join("\n")
    }

    if (hasUnsafeCommitMode(command, commitMatch)) {
      return [
        "COMMIT GATE: this commit form can stage or select changes outside the reviewed index.",
        "Stage the exact changes explicitly, run /code-review, then use git commit without -a or a pathspec.",
      ].join("\n")
    }

    const diff = runGit(["diff", "--cached"], cwd)
    if (!diff) return undefined

    const stagedHash = hashGitObject(cwd, diff)
    const emptyHash = hashGitObject(cwd, Buffer.alloc(0))
    if (!stagedHash || !emptyHash || stagedHash === emptyHash) return undefined

    const receipt = join(repoRoot, ".claude", "review-passed")
    if (!existsSync(receipt)) {
      return [
        "COMMIT GATE: no review receipt found (.claude/review-passed).",
        "Run /code-review on the staged changes first; it writes the receipt when the review passes.",
      ].join("\n")
    }

    const reviewedHash = readFileSync(receipt, "utf8").split(/\r?\n/, 1)[0].trim()
    if (stagedHash !== reviewedHash) {
      return [
        "COMMIT GATE: staged changes differ from the last reviewed diff.",
        "Re-run /code-review so the receipt covers exactly what is about to be committed.",
      ].join("\n")
    }
  } catch {
    // The gate is a reminder against accidental omissions, not a security boundary.
    return undefined
  }

  return undefined
}

function focusedTask(root) {
  const candidates = [".claude/todos.md", ".claude/todos.local.md", "TODOS.md"]
  const relativePath = candidates.find((candidate) => existsSync(join(root, candidate)))
  if (!relativePath) return undefined

  const content = readFocusedTaskFile(join(root, relativePath))
  if (content === undefined) return undefined

  let current
  let focused
  for (const line of content.split(/\r?\n/)) {
    if (/^## .*\[FOCUSED\]/.test(line)) {
      current = { title: line.replace(/^##\s+/, "").replace(/\s*\[FOCUSED\]\s*$/, ""), done: 0, open: 0, next: "" }
      focused = current
      continue
    }
    if (/^## /.test(line)) {
      current = undefined
      continue
    }
    if (!current) continue
    if (/^- \[[xX]\]/.test(line)) current.done += 1
    if (/^- \[ \]/.test(line)) {
      current.open += 1
      if (!current.next) current.next = line.replace(/^- \[ \]\s*/, "")
    }
  }

  if (!focused) return undefined
  const total = focused.done + focused.open
  const lines = [`${STATUS_MARKER} Focused task: ${focused.title}`]
  if (total) {
    lines.push(`Progress: ${focused.done}/${total} milestones done.${focused.next ? ` Next: ${focused.next}` : ""}`)
  }
  lines.push(`Full state: ${relativePath} — manage with /todo (list, done <N>, focus <slug>).`)
  return { text: lines.join("\n"), relativePath, openCount: focused.open }
}

function idleReminder(root) {
  const reminders = []
  const paths = changedPaths(root)
  if (paths.size) reminders.push(`There are ${paths.size} uncommitted path(s) in this repository.`)

  const specsDir = join(root, ".claude", "specs")
  let specFiles = []
  try {
    specFiles = readdirSync(specsDir).filter((name) => name.endsWith(".md"))
  } catch {
    // Missing or unreadable specs are equivalent to no specs for this reminder.
  }
  const inProgress = []
  for (const name of specFiles) {
    try {
      if (/^Status:\s*in-progress\s*$/m.test(readFileSync(join(specsDir, name), "utf8"))) inProgress.push(name)
    } catch {
      // One unreadable spec should not hide the rest of the directory.
    }
  }
  if (inProgress.length) reminders.push(`In-progress spec(s): ${inProgress.map((name) => `.claude/specs/${name}`).join(", ")}.`)

  const task = focusedTask(root)
  if (task?.openCount) reminders.push(`The focused todo has ${task.openCount} unchecked milestone(s) in ${task.relativePath}.`)

  if (paths.size && existsSync(join(root, "STATUS.md")) && !paths.has("STATUS.md")) {
    reminders.push("This repository has STATUS.md; check whether it should be updated for the uncommitted work.")
  }

  if (!reminders.length) return undefined
  return [
    "[claude-workspace] Before ending this session, review the remaining work:",
    ...reminders.map((reminder) => `- ${reminder}`),
  ].join("\n")
}

export default {
  id: "claude-workspace.lifecycle",
  async setup(ctx) {
    const idleReminders = new Map()
    const postEditReminders = new Map()

    await ctx.permission.hook("evaluate", (event) => {
      if (event.action !== "shell") return
      for (const command of event.resources) {
        const message = checkCommit(command, ctx.location.directory)
        if (!message) continue
        event.effect = "deny"
        event.message = message
        return
      }
    })

    await ctx.session.hook("context", (event) => {
      const task = focusedTask(ctx.location.directory)
      if (!task || event.system.some((part) => part.text?.includes(STATUS_MARKER))) return
      event.system.push({ type: "text", text: task.text })
    })

    await ctx.tool.hook("execute.after", async (event) => {
      if (event.status !== "completed" || !EDIT_TOOLS.has(event.tool)) return
      if (postEditReminders.get(event.sessionID) === event.messageID) return
      try {
        await ctx.session.synthetic({
          sessionID: event.sessionID,
          text: POST_EDIT_REMINDER,
          description: "Post-edit self-check",
          delivery: "steer",
        })
        postEditReminders.set(event.sessionID, event.messageID)
        if (postEditReminders.size > 200) postEditReminders.delete(postEditReminders.keys().next().value)
      } catch {
        // A reminder must not turn a successful edit into a failed tool call.
      }
    })

    await ctx.session.hook("experimental.idle", async (event) => {
      postEditReminders.delete(event.sessionID)
      try {
        const reminder = idleReminder(ctx.location.directory)
        if (!reminder) {
          idleReminders.delete(event.sessionID)
          return
        }
        if (idleReminders.get(event.sessionID) === reminder) return

        await ctx.session.synthetic({
          sessionID: event.sessionID,
          text: reminder,
          description: "Session handoff reminder",
          metadata: { source: "claude-workspace.idle" },
          delivery: "queue",
          resume: false,
        })
        idleReminders.set(event.sessionID, reminder)
        if (idleReminders.size > 200) idleReminders.delete(idleReminders.keys().next().value)
      } catch {
        // Session-end reminders are best-effort and must not interrupt idle handling.
      }
    })
  },
}
