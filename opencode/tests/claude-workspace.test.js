import assert from "node:assert/strict"
import { execFileSync, spawnSync } from "node:child_process"
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { afterEach, describe, it } from "node:test"
import plugin, { checkCommit, targetDir } from "../plugins/claude-workspace.js"

const tempDirs = new Set()

function tempDir() {
  const dir = mkdtempSync(join(tmpdir(), "claude-workspace-opencode-"))
  tempDirs.add(dir)
  return dir
}

function git(cwd, ...args) {
  return execFileSync("git", args, { cwd, encoding: "utf8" }).trim()
}

function initRepo(root) {
  mkdirSync(root, { recursive: true })
  git(root, "init", "-q")
  git(root, "config", "user.name", "Toolkit Test")
  git(root, "config", "user.email", "toolkit-test@example.invalid")
  git(root, "config", "commit.gpgsign", "false")
  const hooksDir = join(root, ".test-hooks")
  mkdirSync(hooksDir)
  git(root, "config", "core.hooksPath", hooksDir)
  return root
}

function stageChange(root) {
  writeFileSync(join(root, "change.txt"), "staged change\n")
  git(root, "add", "change.txt")
}

function receiptForStagedDiff(root) {
  const diff = spawnSync("git", ["diff", "--cached"], { cwd: root }).stdout
  const hash = spawnSync("git", ["hash-object", "--stdin"], { cwd: root, input: diff, encoding: "utf8" }).stdout.trim()
  mkdirSync(join(root, ".claude"), { recursive: true })
  writeFileSync(join(root, ".claude", "review-passed"), `${hash}\n2026-12-17T00:00:00Z\n`)
}

function fakeContext(root) {
  const hooks = { permission: {}, session: {}, tool: {} }
  const synthetic = []
  const ctx = {
    location: { directory: root },
    permission: { hook: async (name, callback) => { hooks.permission[name] = callback } },
    session: {
      hook: async (name, callback) => { hooks.session[name] = callback },
      synthetic: async (input) => { synthetic.push(input) },
    },
    tool: { hook: async (name, callback) => { hooks.tool[name] = callback } },
  }
  return { ctx, hooks, synthetic }
}

afterEach(() => {
  for (const dir of tempDirs) rmSync(dir, { recursive: true, force: true })
  tempDirs.clear()
})

describe("OpenCode v2.2.5 lifecycle plugin", () => {
  it("resolves git -C and cd command targets", () => {
    const root = tempDir()
    const repo = join(root, "repo with spaces")
    mkdirSync(join(repo, "nested"), { recursive: true })
    assert.equal(targetDir(`git -C "${repo}" commit -m test`, root), repo)
    assert.equal(targetDir(`cd 'repo with spaces' && git commit`, root), repo)
    assert.equal(targetDir(`cd 'repo with spaces' && cd nested && git add . && git commit -m test`, root), join(repo, "nested"))
    assert.equal(targetDir("git -C repo -C nested commit", root), join(root, "repo", "nested"))
    assert.equal(targetDir("git status", root), root)
  })

  it("blocks a commit when a staged diff has no receipt", () => {
    const root = initRepo(tempDir())
    stageChange(root)
    assert.match(checkCommit("git commit -m test", root), /no review receipt/i)
  })

  it("blocks a stale receipt and does not honor a model-supplied escape prefix", () => {
    const root = initRepo(tempDir())
    stageChange(root)
    mkdirSync(join(root, ".claude"), { recursive: true })
    writeFileSync(join(root, ".claude", "review-passed"), "not-the-staged-hash\n")
    assert.match(checkCommit("SKIP_REVIEW_GATE=1 git commit -m test", root), /differ from the last reviewed diff/i)
  })

  it("rejects auto-staging, pathspec commits, and index mutations in compound commands", () => {
    const root = initRepo(tempDir())
    for (const command of ["git commit -am message", "git commit --all -m message", "git commit file.txt", "git commit -m message -- file.txt"]) {
      assert.match(checkCommit(command, root), /can stage or select changes/i, command)
    }

    writeFileSync(join(root, "change.txt"), "working-tree change\n")
    const result = checkCommit(`cd "${root}" && git add . && git commit -m test`, tempDir())
    assert.match(result, /stages or changes the Git index/i)
    assert.match(checkCommit(`git -C "${root}" add . && git -C "${root}" commit -m test`, tempDir()), /stages or changes the Git index/i)
    git(root, "add", "change.txt")
    assert.equal(checkCommit("git commit-tree HEAD^{tree} -m tree", root), undefined)
    assert.match(checkCommit("git commit --amend -m message", root), /no review receipt/i)
    receiptForStagedDiff(root)
    assert.equal(checkCommit("git commit --amend -m message", root), undefined)
    assert.equal(checkCommit('git commit -m"add"', root), undefined)
  })

  it("checks commits addressed with git -C and catches a receipt made stale by re-staging", () => {
    const root = initRepo(tempDir())
    stageChange(root)
    assert.match(checkCommit(`git -C "${root}" commit -m test`, tempDir()), /no review receipt/i)

    receiptForStagedDiff(root)
    writeFileSync(join(root, "second.txt"), "second staged change\n")
    git(root, "add", "second.txt")
    assert.match(checkCommit("git commit -m test", root), /differ from the last reviewed diff/i)
  })

  it("allows matching receipts, empty staged diffs, unrelated commands, and non-repositories", () => {
    const root = initRepo(tempDir())
    assert.equal(checkCommit("git commit -m empty", root), undefined)
    assert.equal(checkCommit("git status && echo commit", root), undefined)
    assert.equal(checkCommit("echo git commit", root), undefined)
    assert.equal(checkCommit("git commit -m test", tempDir()), undefined)

    stageChange(root)
    receiptForStagedDiff(root)
    assert.equal(checkCommit("git commit -m reviewed", root), undefined)
  })

  it("denies matching commits through the v2.2.5 permission evaluation hook", async () => {
    const root = initRepo(tempDir())
    stageChange(root)
    const { ctx, hooks } = fakeContext(root)
    await plugin.setup(ctx)
    const event = { action: "shell", resources: ["git commit -m test"], effect: "allow" }
    await hooks.permission.evaluate(event)
    assert.equal(event.effect, "deny")
    assert.match(event.message, /no review receipt/i)
  })

  it("adds focused-task context once per model context", async () => {
    const root = tempDir()
    mkdirSync(join(root, ".claude"), { recursive: true })
    writeFileSync(join(root, ".claude", "todos.md"), [
      "# Tasks",
      "## opencode — Implement lifecycle support [FOCUSED]",
      "*Started: 2026-12-17 | Estimated effort: 1 day*",
      "- [x] 1. Verify the API",
      "- [ ] 2. Add the plugin",
      "",
    ].join("\n"))
    const { ctx, hooks } = fakeContext(root)
    await plugin.setup(ctx)
    const event = { system: [] }
    hooks.session.context(event)
    hooks.session.context(event)
    assert.equal(event.system.length, 1)
    assert.match(event.system[0].text, /Focused task: opencode — Implement lifecycle support/)
    assert.match(event.system[0].text, /Progress: 1\/2 milestones done/)
  })

  it("handles missing and zero-milestone focused-task state", async () => {
    const root = tempDir()
    const { ctx, hooks } = fakeContext(root)
    await plugin.setup(ctx)
    const noTask = { system: [] }
    hooks.session.context(noTask)
    assert.deepEqual(noTask.system, [])

    mkdirSync(join(root, ".claude"), { recursive: true })
    writeFileSync(join(root, ".claude", "todos.md"), "## Focused note [FOCUSED]\n")
    const emptyTask = { system: [] }
    hooks.session.context(emptyTask)
    assert.match(emptyTask.system[0].text, /Focused task: Focused note/)
    assert.doesNotMatch(emptyTask.system[0].text, /Progress:/)
  })

  it("queues post-edit checks only after successful edit tools", async () => {
    const { ctx, hooks, synthetic } = fakeContext(tempDir())
    await plugin.setup(ctx)
    await hooks.tool["execute.after"]({ tool: "write", sessionID: "ses-1", messageID: "msg-1", status: "completed" })
    await hooks.tool["execute.after"]({ tool: "edit", sessionID: "ses-1", messageID: "msg-1", status: "completed" })
    await hooks.tool["execute.after"]({ tool: "edit", sessionID: "ses-1", messageID: "msg-2", status: "completed" })
    await hooks.tool["execute.after"]({ tool: "edit", sessionID: "ses-1", messageID: "msg-2", status: "error" })
    await hooks.tool["execute.after"]({ tool: "bash", sessionID: "ses-1", messageID: "msg-2", status: "completed" })
    await hooks.session["experimental.idle"]({ sessionID: "ses-1" })
    await hooks.tool["execute.after"]({ tool: "edit", sessionID: "ses-1", messageID: "msg-2", status: "completed" })
    assert.equal(synthetic.length, 3)
    assert.equal(synthetic[0].delivery, "steer")
    assert.match(synthetic[0].text, /syntax errors, missing imports/)
  })

  it("queues one idle reminder without resuming the session", async () => {
    const root = initRepo(tempDir())
    writeFileSync(join(root, "STATUS.md"), "status\n")
    git(root, "add", "STATUS.md")
    git(root, "commit", "-qm", "initial status")
    mkdirSync(join(root, ".claude", "specs"), { recursive: true })
    writeFileSync(join(root, ".claude", "specs", "active.md"), "Status: in-progress\n")
    writeFileSync(join(root, "change with spaces.txt"), "uncommitted\n")
    const { ctx, hooks, synthetic } = fakeContext(root)
    await plugin.setup(ctx)
    const event = { sessionID: "ses-idle" }
    await hooks.session["experimental.idle"](event)
    await hooks.session["experimental.idle"](event)
    assert.equal(synthetic.length, 1)
    assert.equal(synthetic[0].delivery, "queue")
    assert.equal(synthetic[0].resume, false)
    assert.match(synthetic[0].text, /uncommitted path/)
    assert.match(synthetic[0].text, /active\.md/)
    assert.match(synthetic[0].text, /STATUS\.md/)
    assert.match(synthetic[0].text, /2 uncommitted path/)

    writeFileSync(join(root, ".claude", "specs", "active.md"), "Status: done\n")
    await hooks.session["experimental.idle"](event)
    assert.equal(synthetic.length, 2, "the changed reminder is queued once")
    git(root, "add", "-A")
    git(root, "commit", "-qm", "finish test work")
    await hooks.session["experimental.idle"](event)
    assert.equal(synthetic.length, 2, "the reminder clears after no outstanding work remains")
    writeFileSync(join(root, "new change.txt"), "new work\n")
    await hooks.session["experimental.idle"](event)
    assert.equal(synthetic.length, 3, "a later handoff can queue a fresh reminder")
  })
})
