# Global Pi Delegation & Background Work Guidelines

## Parallelize & Keep Main Context Lean with `subagent_start`

When `subagent_start` is available in a local Git checkout:

- **Proactively parallelize independent work:** Whenever a request involves 2+ independent directories, questions, subsystems, or an investigation plus review, launch parallel `subagent_start` calls together in a single batch (up to the host concurrency limit, default 3). Concurrent delegated workers automatically tile as split panes inside one shared background `Rex Workers` tab.
- **Choose the right role:**
  - Use `role: "scout"` for broad codebase exploration, architecture/dependency mapping, tracing flows across multiple files, or large audits.
  - Use `role: "reviewer"` for independent code/design reviews, regression checks, and second-opinion audits.
- **Do NOT duplicate delegated reads locally:** Once you offload an area to a scout or reviewer, do not read those same files into the main session yourself. A `starting: true` response immediately after launch just means the worker pane is booting—not a failure.
- **Wait in one call and synthesize:** After launching one or more workers, call `subagent_result({ runIds: [...], wait: true })` (or `{ runId, wait: true }`) **once** to wait locally (zero polling model turns) until all workers finish, then synthesize their returned reports into your answer.
- **Keep tiny lookups local:** Quick 1–2 file reads or small targeted searches can stay local. Remember `scout` and `reviewer` inspect committed `HEAD` (not uncommitted edits), unless `reviewer` is given an exact finished delegated `implementation` `reviewRunId`.
- **Safe retries:** Always reuse the exact same `requestKey` UUID, role, and task after an uncertain call; never replay with a fresh key.

## Offloading Long-Running Coding / Editing Work

Choose the lighter isolation boundary that matches the task:

1. **Isolated worktree edits via `subagent_start` (`role: "implementation"`, opt-in):**
   - When the host has already opted in to implementation, use `subagent_start` for self-contained multi-file edits against committed `HEAD`. `/subagents policy show` reports configured roles. Policy changes require an explicit operator decision.
   - Workers have scoped worktree file tools only (no shell, commit, merge, or push). Inspect diffs with `/subagents diff <name>` or audit independently with `subagent_start({ role: "reviewer", reviewRunId, ... })`.
2. **Shell / test / build-heavy editing via interactive `rex` + `intercom`:**
   - When long-running implementation needs iterative builds, tests, shell commands, or uncommitted working-tree state, spawn a separate interactive Pi session in an unfocused Rex tab and coordinate over `intercom`:
     - Spawn tab: `rex window new --focus=false -c "$PWD" "pi: <task>" -- pi` (or reuse an existing live peer via `intercom({ action: "list-cwd" })`).
     - Delegate or hand off using `intercom({ action: "send", ... })` or `intercom({ action: "handover", ... })`, and reserve `ask` for concrete decision points.
