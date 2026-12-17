# AGENTS

Repository-specific rules for agents working in this dotfiles repository. They
add to the global instructions and the `repository-workflow` skill.

## Local integration

- Integrate each task branch as one single-parent commit on local `main`.
  If the branch is already one commit directly on top of `main`, fast-forward
  it. Otherwise, create a temporary integration branch and worktree from the
  current `main` tip and run `git merge --squash <task-branch>` there. Leave
  the original task branch unchanged.
- Review the staged diff against `main` before committing with a Conventional
  Commit subject. Preserve `main`'s `flake.lock` updates and stop on conflicts
  or an unexpected diff. If there is no net change, report that `main` did not
  move and do not create a commit.
- Run the relevant checks on the resulting commit. Verify that its only parent
  is the recorded `main` tip and that `main` has not moved, then fast-forward
  with `wt step push --format=json main` from the verified worktree. If `main`
  moves, stop and prepare and verify a fresh squash on the new tip. Do not
  create a merge commit as a fallback.
- Standing approval: once the checks pass, this local integration and removal
  of the integrated task and temporary integration worktrees and branches are
  pre-approved here. Push and rebuild still require an explicit request.
- Exception: a separately and explicitly requested local `main` replacement
  with a history-rewrite candidate may use the guarded procedure in the
  `repository-workflow` skill. Standing integration approval does not authorize
  this replacement, and the publishing rules below remain unchanged.

## Verification

- List the Nix checks and what they cover:
  `nix eval --json .#checks.aarch64-darwin --apply builtins.attrNames`.
  Names group by area: `home-*` and `darwin-*` evaluate the profile outputs,
  `pi-*` cover Pi configuration and the coordinator skill, `obsidian-*`,
  `neovim-*`, and `marksman-binary` cover the editor setup, `opencode-v2`
  validates the generated OpenCode configuration, `code-review-helper` runs the
  code-review skill's planning helper against Git fixtures, `rebuild-source` covers
  `bin/rebuild` source selection and release-tag input bumps, `rex-*` cover Rex labels, and
  `yabai-signed-app` covers the signed app. Run any
  newer checks the command lists for areas you change.
- Run one check: `nix build --no-link .#checks.aarch64-darwin.<name>`. Run
  `nix flake check --no-build` for a broad evaluation of every output and
  `nix fmt -- --ci` for Nix formatting (both run in CI; `nix fmt` fixes it).
- The `rex-lua` flake check runs every `tests/rex/*.lua` script with Lua 5.1.
  Build it when changing Rex actions, key bindings, or pickers; Linux CI builds it too.
- Nix only sees tracked files: `git add` new files (intent-to-add is enough)
  before evaluating or building.

## Rebuild

- Personal profile from a local checkout, run from `main` after integration:
  `rebuild --profile personal --repo <path to the main worktree> --commit-message "<conventional commit subject>"`.
  Run it in a visible Rex split as the global instructions describe.
- Work hosts rebuild from their own profile repository, not from this one.

## Publishing

- Push only on explicit request, as a fast-forward of `main` to `origin`. First
  scan the unpushed commits with
  `gitleaks git --config .gitleaks.toml --redact --log-opts="origin/main..main"`
  and stop on any finding.
