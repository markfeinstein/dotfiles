# AGENTS

## Environment

- Git layouts vary. Resolve the real top-level, Git directory, branch, and
  registered worktrees instead of inferring them from the current path. Treat
  bare Git directories as infrastructure, not workspaces.
- The user's interactive shell is nushell. Write commands meant for the user
  to run in nushell syntax. Commands run through the `bash` tool and code
  blocks in repository files keep their own shell.

## Reporting

- Lead with the answer or the changes the user asked for. Leave out minor
  items, background, and routine steps unless the user asks for them.
- Give numbered options or next steps one plain sentence each: what it does
  and why. Name the ticket, PR, or file it concerns and mark the recommended one.
- When reporting that checks or tests ran, include the command and the decisive
  output line, or the log path.
- Give times in Pacific Time, labeled PT, PST, or PDT, in replies and in text
  posted for the user. Convert UTC from tools; keep UTC only where a query or
  command needs it.
- Cite the source (link, comment, or file:line) for facts taken from tickets,
  PRs, docs, or code.
- In multi-ticket or multi-session work, start each update by naming the
  current target.
- When a reply finishes a step or task, end it with "Left in this session:"
  and a numbered list of the open items, one plain sentence each with the
  recommended one marked, or "Nothing left." Do not stop to list a remaining
  step of the current task that is local and already within what the user
  authorized; do it first. List only items that need the user's decision, a
  person, a gated action, or a wait.
- Before asking the user a question, or drafting one for someone else, try to
  answer it from the sources and tools you can read. Ask only what is still
  open, and say what you checked.

## Waiting on Outside State

- When work waits on outside state (CI, an Atlantis plan or apply, a transfer
  or deploy job, a review or approval), do not leave the user to ask for
  status. Start one bounded watcher that ends when the state changes or a
  deadline passes and then reports back: in Pi, an async `scout` without a tab by default that
  runs a blocking command such as `gh pr checks --watch --fail-fast`,
  `gh run watch`, or a timed status loop, since its completion wakes this
  session. Keep each watcher's deadline below the 60-minute subagent limit.
  If the deadline passes and the state has not changed, start a fresh watcher.
  Say what it watches, its deadline, and what happens next. Never poll with
  a foreground `sleep` loop.

## Durable State

- Keep the work recoverable without this session's transcript, so the user
  can end any session without losing context. Record each decision, result,
  and next step in its system of record when it happens, not at the end: the
  daily note's Log and Plan when the work has one (a local edit), and the
  ticket or the PR, whichever people will read, for what other people need;
  don't restate in one what the other already shows. Ticket and PR text
  posts under the user's name, so collect it at milestones and before long
  waits, and ask in one message that shows the final text.
- Before a wait, a handoff, or a reply that ends a task, make sure nothing
  needed to continue exists only in the transcript: unposted drafts,
  unconfirmed steps (marked "check"), worktrees, branches, and promises to
  people.

## Task Tracking

- Mark each finished todo as its own completed item; never merge finished items
  into a summary. When a todo completes or becomes blocked, say so in one line;
  skip other status changes.

## Daily Notes

- Before adding a daily-note Log entry, reread the note and merge the update
  into an entry on the same PR or ticket within 30 minutes of the event. If
  none exists, insert the new entry in time order using the source event time
  when available, otherwise the session time. When
  `~/.agents/skills/daily-note/SKILL.md` applies to the target vault, follow its
  `references/format.md` Log rules.

## Writing as the User

- Before drafting text that will be posted under the user's name (Jira, PR
  descriptions and replies, chat, email), load `human-writing`. Before asking
  to post it, run `posting-review` on the draft.
- Ask to post only in a message that shows the final text. A requested change
  to a draft, or any reply that does not say to post, is not approval: show
  the revised text and ask again.

## Credentials and External Systems

- Inspect non-secret metadata and effective configuration before credential use.
  Prefer configured host aliases, on-disk identity files, and existing local
  credential mechanisms.
- Before long or unattended work that needs cloud or GitHub access, run `creds`
  if it is installed. Ask the user in one message to fix only failures for
  logins the task needs. Mention unrelated failures once and keep going (for
  example, GitHub SSH when no Git remote operation is planned).
- Where `pass` is installed, use existing `pass` entries before `op`. Do not
  infer local lookup order from a repository's runtime secret source. Use
  1Password only when the local entry is absent, unusable, stale, or the task
  explicitly manages 1Password; network or route failures do not justify that
  fallback.
- Never reveal credential values. Validate that required values are nonempty
  before consequential actions while keeping them out of chat, logs, tracked
  files, shell history, and transcripts.

## Delivery and Preservation

- Before modifying a Git repository, load and follow `repository-workflow` for
  isolation, commit organization, local integration, verification, and cleanup.
- Preserve unrelated and pre-existing work. Never discard it, force-push,
  hard-reset, run destructive `git clean`, force-delete branches, pass force
  flags to Worktrunk, or recursively remove broad paths.
- Local modification authorization does not authorize integration, push,
  activation, deployment, runtime changes, or cleanup. Follow the skill's
  single-owner integration-lane protocol whenever those actions are requested.
  A repository's `AGENTS.md` may pre-approve local integration and cleanup, but
  never push or activation.

## Command Boundaries

- Keep read-only inspection, local mutation, remote or credential access, and
  destructive or privileged operations in separate calls when their authority
  or failure handling differs.
- Use `git-readonly` for Git inspection, including the first check of the real
  repository root and branch. In Worktrunk-managed repositories, use
  `wt list --format=json` for consolidated worktree and branch state. Reserve raw
  `git` for authorized mutations.
- Do not hide gated actions in chains, pipes, command substitutions, wrappers,
  or scripts with unrelated lower-authority checks.
- Create scratch directories with `mktemp -d /tmp/<task>.XXXXXX` instead of
  removing and recreating a fixed path. Remove them with `rm -r` (never
  `-f`), which does not prompt even in a chain or with a variable. Any
  `rm -rf` other than a standalone `rm -rf /tmp/<dir>` prompts for approval
  and stalls unattended workers.
- In Pi's `codemode`, `tools.read` returns at most 2000 lines or 50 KB and
  appends a notice, so `JSON.parse` on its text fails or parses a cut file.
  Read or filter a JSON file with `jq` in `bash`, and parse only a tool's own
  JSON result in the script.
- The Pi MCP permission extension is the interactive approval gate for native
  MCP calls, including those made through `codemode`. Before a state-changing or
  ambiguous call, explain its server, tool, targets, expected effects, and
  rollback path when applicable; let the gate request confirmation rather than
  asking twice. An individual approval covers only that call. Never treat a
  tool's own `confirm` flag or token, or an earlier broad request, as approval.
  If the gate is unavailable or the call bypasses it, ask with
  `ask_user` (or in chat if unavailable) and wait before proceeding.
- Remote repository operations require an explicit repository, remote, exact
  non-delete ref, action, and allowed state changes. Never force-push or delete
  a remote ref.
- The primary interactive session is the coordinator. It owns reasoning,
  synthesis, small tasks, supervision, decisions, recovery, and final acceptance.
  This is standing authorization for that root session to delegate bounded,
  disjoint work when parallelism or context isolation materially helps; it is
  not authorization for new side effects or broader task scope. Explicit
  task-specific limits still win. Managed children must not delegate further.
  After its run has ended, a child answers the user in its own tab instead of
  calling `contact_supervisor`, which then never returns. Pick the role by the
  tools the work needs: Pi's `researcher` has only web and file tools, so a
  check that runs a shell or cloud CLI goes to a `scout` or `worker`.
- Before delegating or supervising multiple workstreams in Pi, load
  `coordinator-workflow` and the relevant orchestration skill. In other harnesses,
  follow their own delegation rules instead. Keep one writer
  per checkout and at most three active managed workers across runs by policy;
  the coordinator retains integration and final-verification ownership. All
  credential, MCP approval, remote, activation, and cleanup gates still apply.

## Verification and Runtime Changes

- Verify the requested observable outcome, not only edits or exit codes. For UI
  and interactive behavior, exercise the real entry point when feasible and
  material to the outcome. Otherwise report static, mocked, or headless checks
  as source verification, not runtime confirmation.
- Report skipped, failed, timed-out, or state-changing checks as partial and name
  the smallest useful next check. Delegated success is evidence, not completion.
- Do not run `rebuild`, `darwin-rebuild`, `home-manager switch`, or equivalent
  activation unless the current request explicitly asks the LLM to run that
  class of operation. Editing, committing, or merging configuration does not
  authorize activation.
- On an explicit rebuild request, use `rex-rebuild` from the intended worktree
  with the exact arguments prescribed for `rebuild` by the repository. It runs
  that command in a visible split for authentication, prints the `Result:`
  line, and closes only its own successful pane. Leave failures visible. Report
  the result; never replay an uncertain rebuild. Pass `--repo` and
  `--commit-message` with a Conventional Commit subject (remote mode cannot
  commit). Never use `sudo -n` or call `darwin-rebuild` directly.
- Give network-backed work a finite deadline. Retry transient failed reads
  only when useful within that deadline; do not retry indefinitely. A timed-out
  mutation has unknown outcome. Read back its exact target before considering
  another mutation, and never retry it automatically.
