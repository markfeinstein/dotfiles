---
description: Hand all of this session's outstanding work to a fresh Pi session in a split pane below
argument-hint: "[topic] [focus for the next session]"
---
Hand off this session's work to a fresh Pi session. Arguments: "${@:-}". The new session takes over all of this session's outstanding work, not only the current thread. Invoking this command authorizes writing the handoff directory, removing scratch files this session created, and opening one new Rex pane running Pi below this one. It does not authorize remote, Jira, GitHub, cloud or Git changes; if one seems needed first, ask.

1. **Inventory.** Go through the whole session, including its todo list, and list every open item it owns: unfinished steps, pending next steps, scheduled or waited-on events with their times, live watchers or managed workers, and items the user deferred to later. Then list what would be lost if this session closed: uncommitted or unmerged work (worktree, branch, path), drafts not yet posted, approvals asked for but not answered, decisions made in chat but not recorded in a ticket, PR or commit, steps whose result was never confirmed, and scratch or credential files this session created. Show the list. If watchers or managed workers are still running, say so and ask whether to wait for them or stop them. Record what belongs in a system of record first: local daily-note Log and Plan entries directly, ticket or PR text as drafts shown in one message for approval. If something is still only in this session after that, say so and ask before continuing.
2. **Write the handoff.** Create `~/.pi/agent/handoffs/<YYYY-MM-DD>-<topic>/HANDOFF.md`, using the topic from the arguments or a short slug for the work. Keep it under about 80 lines, in this order:
   - Title, date, and this session's id (`$PI_SESSION_ID`), noting that `session_recall` on it has the detail.
   - **Rules:** ground rules the user set in this session (approvals, people to defer to, writing style, change windows), quoted or close to it.
   - **State:** where the work stands, naming the source of truth for each thread (ticket, PR, file) rather than copying it.
   - **Next:** every open item from the inventory, in order, each with what to check first, its owner if another session or person has it, and any time it is due.
   - **Running:** live watchers and managed workers with their run IDs and worktrees, and scheduled waits. Managed runs report only to this session, so before closing it let them finish and record their results, or stop them; the next session rechecks their worktrees instead.
   - **Open questions:** who owes what answer.
   - **Gotchas:** quirks found the hard way (auth steps, ids, commands that fail).
   - **Cleanup:** leftover worktrees, branches and scratch paths, and who should remove them.
   Mark anything not confirmed by a tool result as "check". No secrets: name where credentials come from, never their values.
3. **Config.** If the next session needs non-secret config this session built by hand (a kubeconfig context, an AWS profile file), copy it into the handoff directory and point to it. Never copy tokens, keys or session caches.
4. **Clean up.** Remove scratch directories and temporary credentials this session created and the next one will not need, each with its own `rm -r` command. List anything left behind on purpose.
5. **Start the next session.** Load the `rex` skill. Split a new pane below this session's pane, labeled with the topic, in the working directory the work needs, running Pi on this session's provider, model and thinking level:
   `rex split -s "$REX_SESSION" -b "$REX_BLOCK" --split=below --label <topic> -c <dir> --json -- pi --provider "$PI_PROVIDER" --model "$PI_MODEL" --thinking "$PI_REASONING_LEVEL" "<start prompt>"`
   The start prompt says which session it takes over from and that it now owns all of that session's outstanding work, tells it to read the handoff in full and follow its Rules, to recheck live state before acting, to put the Next items in its own todo list, and to get the user's approval in that session before any remote or state-changing action, then names the first thing to report. Include the focus from the arguments if given. Confirm the pane started.
6. **Report.** Give the handoff path, the new pane's label, what was cleaned up, and anything still only in this session. Say the user can close this pane. Then stop working in this session.
