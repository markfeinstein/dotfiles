# Pi coordinator and visible Rex workers

## Intended workflow

The primary interactive Pi session does most reasoning, synthesis, and small
changes. It delegates bounded independent work only when parallelism or context
isolation pays for the overhead. Standing authorization in
`agents/global-instructions.md` permits that choice; it does not grant new
side-effect authority. Managed children cannot delegate further.

`coordinator-workflow` supplies the multi-workstream procedure. pi-subagents owns
managed worker lifecycle, missions, supervisor requests, artifacts, and results.
In 0.91, `subagent` launches one child or a `tasks` array. Scripts use
`subagent_workflow`; use `subagent_status`, `subagent_reply`, `subagent_steer`,
`subagent_stop` and `subagent_resume` for supervision. Check the tools exposed
through codemode if they are not listed directly. No loader or separate
delegation skill is needed. Intercom remains for peer sessions. Rex supplies
visible background tabs, not a second scheduler. There is no periodic manager
LLM or automatic mutation replay.

Scouts run without a terminal tab by default, including async CI watchers. Async
completion still wakes the parent. Use `options.machine: "local"` on the launch
when you want a visible scout. Researcher, evidence-auditor, worker, reviewer,
and oracle keep their visible placement; model choices are unchanged.
Inside Rex, local placement opens a background tab; inside Herdr, Herdr takes
precedence. Outside those supported terminals, launch fails closed. Writers need
pre-created isolated worktrees: placed workers do not support pi-subagents'
automatic managed-worktree option.

### Limits and safety

- Policy: at most **three active managed workers across runs**.
- `globalConcurrencyLimit = 3`: a **per-run** scheduling limit, not a fleet cap.
- `maxActiveAsyncRunsPerSession = 2`: top-level async admission, not total workers.
- `maxSubagentDepth = 1`: no grandchildren by default.
- Existing one-hour timeout, five-minute pre-deadline checkpoint, active-run
  prompt, and spawn ceilings remain. A checkpoint request is not proof of a stop.
- Parent instructions and guardrails are not a sandbox. Placed launches have
  their own resource and tool restrictions; verify worker-side gates in the
  actual environment before giving a writer consequential work.
- Pausing scheduling, requesting checkpoints, interrupting execution, and
  cancelling runs are distinct. Human takeover requires confirmed exclusive
  ownership; restarting afterward requires explicit hand-back and reconciliation.

## Worker tab labels

For local Rex, the patch keeps the generated `subagent-<8 hex digits>` title
instead of the upstream task title so the label and mute hooks still recognize
workers. These labels become `Agent · <project> · <branch> · <run suffix>`.
The per-window state stores the suffix so branch changes and subsequent
label-hook processes keep both the
worker marker and identity. Long labels reserve room for the suffix within the
128-character limit. Human-renamed labels are left alone. Old three-column
state preserves the Agent marker but cannot recover an ID already lost.

`python3 nix/tests/rex-label-window.py` exercises the real shell script using
strict mock Rex/Git executables, including reloads, custom labels, legacy state,
and long names. `checks.aarch64-darwin.rex-worker-labels` runs it under Nix. These
are mocked integration checks, not confirmation of live title hooks; they never
rename operator tabs.

## Retiring a worker

After verifying a successful top-level async single worker, its coordinator runs
`rex-accept-worker RUN_UUID --evidence "what I verified"`. It checks the
pi-subagents status, placement journal, writer lease, current Rex block and
process, and transcript modification time. A private acceptance receipt beside
the worker transcript is written before issuing one block close. A sibling pane
survives. The command does not delete the transcript, lease, or worktree.
For an ungated run (`not-required`, level `none`), the coordinator's explicit
`--evidence` is sufficient acceptance. Writer runs with a review gate need a
recorded independent review before retirement can close their tab, unless the
coordinator passes `--no-review REASON`: that retires a writer whose review never
ran and keeps the reason in the receipt, but still refuses a review with findings.
Given a workflow's run UUID, the command finds each child run from the
workflow's steps and retires each one with the same checks; it reports every
refused child and exits nonzero if any was refused. A run that never had a Rex
tab (no owner record and no placement journal, such as a scout with
`machine: false`) is reported as having nothing to close, and so is a run whose
tab is already gone (Rex reports the block missing).
A missing or ambiguous record, changed transcript, focused worker, failed or
pending review, or an existing receipt stops retirement. Keep human-taken-over
workers; this is an explicit coordinator decision, not an inactivity sweep.
Unplaced scouts and placements without per-run proof need no automatic close.
Read-only workers close their own tabs after a successful task, and a worker
that never accepted its task fails with its tab closed; see the pi-subagents
patches above.

## Worker tab sounds

The `rex-worker-mute` Pi extension mutes a worker's tab in every connected Mac
app while the worker is working, so Rex's activity sounds and badges come only
from tabs that need you. A tab counts as a worker when its label is
`subagent-<8 hex digits>` or starts with `Agent · `, or when pi-subagents set
`PI_SUBAGENT_CHILD=1`. The tab is unmuted while a question tool is open and once
the worker settles. Muting is best-effort and never blocks the worker.
`node --test agents/extensions/rex-worker-mute.test.ts` covers the state changes
with a fake Rex.

## Configuration surface

Profiles can merge runtime settings without replacing the generated file:

```nix
dotfiles.pi.subagentConfig = {
  globalConcurrencyLimit = 1;
  maxActiveAsyncRunsPerSession = 1;
};
```

The single package slot defaults to `pkgs.pi-subagents`: the `pi-subagents` flake
input, which `rebuild` moves to the newest upstream `vX.Y.Z` tag before each lock
update, built from source with the patches in `nix/patches/pi-subagents/`
applied in name order with no fuzz. A release that moves the patched code fails
the build; refresh the patches on a branch based on the new tag and export them
with `git format-patch`. A profile can still replace the slot with another
package:

```nix
dotfiles.pi.subagentPackageSpec = "/absolute/path/to/pi-subagents-task-worktree";
```

Do **not** add the patched package to `packageSpecs` as a second copy. Both parent
and worker must load the same source. A local path is host-specific and must be
kept present; for durable distribution, review and publish a pinned package in a
separately authorized step.

## Restoration scope and rollout

Upstream 0.91.0 saves local pane transcripts and finds a Rex session from
`REX_BLOCK` without `REX_SESSION`, replacing the old 02 patch. The default
package keeps additional ownership checks in `nix/patches/pi-subagents/01-*.patch`.
Unlike upstream's automatic pane closure on resume, the local Rex path refuses
to displace a live writer. Only a top-level async worker with a local Rex
recovery descriptor can use this path. Foreground resume is refused before
any Rex tab is closed. Retire accepted tabs with the checks above, not
`subagent_dismiss`.

`03-*.patch`
hands each prompt to a placed Pi with `rex send --submit`, resends it once if
the Pi has not accepted it after 15 seconds, and then fails the run with the
pane's last screen; a child that never accepted any task has its tab closed.
Before it, a lost keystroke left the worker idle until the run's deadline.
`04-*.patch` closes a read-only child's tab (no `edit` tool) when its last
prompt succeeded, unless the tab is focused.

The patch keeps canonical Pi JSONL history, parent/workspace/contract identity,
and an exclusive runner-plus-Pi writer lease. It restores into a new background
tab using `subagent_resume` only after the old Pi writer is gone. An
idle retained Pi still counts as a writer. It refuses arbitrary transcripts,
foreign parents, missing ownership evidence, and changed launch contracts.

It does not provide automatic coordinator/server restart recovery, cross-parent
adoption, or a general workflow-child restore guarantee. Explicitly cancelled
runs retain the existing non-resumable semantics; use supported pause/interrupt
controls when continuation is intended. Never reopen a managed transcript by
hand or delete its lease while managed ownership exists.

### Adoption checklist — not executed by these source changes

1. The work-profile repository still needs a separate update to its locked
   shared-dotfiles input. Changing this source does not update that pin.
2. Check that parent and child load exactly one matching patched copy.
3. Preflight exact configured model IDs against the active registry. During
   development, `github-copilot/gpt-6.1-terra` was unavailable while the explicitly
   chosen `openai/gpt-6.1-terra` launch override was accepted. This is evidence of
   environment drift, **not** a persistent replacement recommendation.
4. Obtain explicit authorization before package installation/update, activation,
   or restarting sessions. These commits perform none of them. Existing running
   sessions continue with their original tools and instructions.
5. In a disposable fixture, verify project trust, package loading, model access,
   actual child tool/permission gates, background tab labeling, and native
   supervisor replies. A development worker failed before bridge startup;
   the production cause remains undiagnosed. Do not bypass prompts with a broad
   approval flag or assume the restore patch fixes that failure.
6. Exercise one authorized low-risk task through the real coordinator tool:
   launch, checkpoint/interrupt, confirm writer closure, resume, verify native
   context, and confirm only one final result is accepted. Keep the fixture's
   worktree unchanged by other writers. Only then scale out.

Rollback is a separately authorized configuration/activation change: return the
single package slot to the pinned release and restore prior settings if needed.
Do not roll back while workers are active or discard their transcripts/worktrees.

## Verification and evidence boundaries

- `python3 nix/tests/pi-coordinator-structure.py` checks skill shape, fixture
  structure, and safety text. It is not a behavioral evaluation.
- `nix build --offline --no-link .#checks.aarch64-darwin.pi-coordinator` evaluates
  defaults/profile overrides, preserved models, package substitution, skill
  installation/exclusion, and runs the structural checks. It does not activate.
- `agents/skills/coordinator-workflow/evals/` contains unexecuted routing and
  behavior scenarios plus a matched-baseline evaluation plan. No skill efficacy
  or live model-compliance improvement is claimed.
- The companion source has passing unit/integration suites and a real-Pi/private-
  Rex restoration smoke test with a local deterministic model endpoint. That
  smoke verifies native history/context preservation, duplicate-writer refusal,
  and process closure, not production auth, guardrails, reasoning, or the full
  interactive coordinator resume path.

No additional orchestration plugin is installed. pi-sessions keeps search,
recall, and titles; its overlapping messaging/subagent/handoff features remain
disabled. No push, integration, activation, live package edit, or existing-tab
rename is performed by these source-only changes.
