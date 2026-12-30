# Rex delegation in Pi

Home Manager installs one private, pinned Pie package. It includes Jobs, Subagents,
Review, and Watches. It does not separately load the development checkout, the
retired background-task plugin, or a standalone Writer launcher. The ordinary
Pi profile and saved-session locations are unchanged.

## Host policy

No Home Manager activation hook or first-use bootstrap is required. An existing
private delegation policy is used as-is. Installing Pie does not create,
upgrade, or expand a policy and does not authorize commands or test suites.

Use `/subagents policy show` to inspect the current roles. To set up a new,
checkout-bound policy, open normal Pi in that checkout and confirm the following
command in the installed extension's TUI. Supply trusted absolute paths to Node,
raw Pi, and Rex binaries outside the checkout:

```text
/subagents policy setup --node ABS --pi ABS --rex ABS
```

New policies are read-only by default. Operators can configure a policy created
by Subagents for that exact checkout using `/subagents policy config`. For example:

```text
/subagents policy config --roles scout,reviewer --limit 3
/subagents policy config --scout PROVIDER/MODEL:EFFORT
/subagents policy config --scout inherit
```

Enabling implementation requires both explicitly listing `implementation` and
passing `--allow-implementation`, with confirmation. Existing legacy policies,
custom roots, runtime pins, and stored whitelists are not rewritten or adopted
for mutation by the new policy command. Don't remove those files just because
Pi's package changed.

## Running and inspecting workers

- Use `subagent_start` in a saved Pi session in a verified local Rex pane.
  Read-only workers use the parent profile's supported physical model and effort
  unless an exact host override applies; no provider aliases, clamping, or
  silent model substitution. Implementation workers reject a model that depends
  on Pi profile extensions, ambient credentials, or a temporary API key.
- Read-only workers run scoped tools. Opted-in implementation workers get file
  tools only in their isolated worktree, not a shell or Git mutation tools.
- Use `/subagents status` or `/subagents diff` for saved runs, and use
  `subagent_result({ runIds: [...], wait: true })` to wait locally for several
  exact runs without polling model turns. Reuse the exact request UUID, role, and
  task if launch acknowledgement is lost. Reopening Pi never replays a launch.
- Review can collect and send confirmed feedback through the Subagents bridge.
  A revision from a finished worker requires a verified snapshot and a fresh
  independent worktree. Legacy workers are not adopted for active controls.
- For shell, build, or test-heavy work needing an uncommitted checkout, use a
  separate interactive Rex pane coordinated through Intercom, rather than
  expanding the worker's permissions.

## Packaging and rollout

The `pie` flake input currently pins a local checkout by exact Git revision.
This source is local-only: it does not assume a published npm package or a remote
Git repository. The Nix derivation builds the full package without npm installs.
For another machine, supply an approved source accessible there; confirm any
imported-code distribution terms before publishing it.

Before switching the normal `personal` generation, drain legacy jobs, workers,
and watches, then close the old Pi sessions. Do not load the retired extension
alongside Pie on the same profile. The normal generation uses the existing Pi
agent directory and keeps independent job and worker state paths. If necessary,
roll back to the previous Nix generation to reopen a legacy dedicated profile;
leave its original settings, state, and source checkout intact.
