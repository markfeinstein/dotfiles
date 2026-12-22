# dotfiles

My Nix-managed Home Manager configuration for macOS and Linux. The repository
also exports reusable modules for downstream flakes that want to override the
personal defaults.

## Output contract

On macOS, select a profile without specifying a hostname. This repository exports:

```text
darwinConfigurations.personal
darwinConfigurations.work
```

`--host` and `DOTFILES_HOST` select an exact nix-darwin output. Without an
explicit override, bootstrap and rebuild use the macOS LocalHostName and then
`hostname -s` when a matching host output exists, falling back to the selected
`personal` or `work` profile output otherwise. The selected configuration must
declare the selected profile.

Linux uses profile outputs:

```text
homeConfigurations.<system>-personal
homeConfigurations.<system>-work
```

Reusable `common`, `personal`, and `work` modules are exported under
`darwinModules` and `homeModules`. Downstream flakes can combine a profile with
their own host modules.

`nix/modules/profile.nix` is the single shared profile module. It declares the
profile name and user option schema and, when evaluated by Home Manager, maps
those values to its username, home directory, and state version. The files under
`nix/profiles/` contain only actual `personal` and `work` policy choices.

Home Manager's `home.stateVersion` remains an explicit `mkDefault` because it is
a compatibility contract, not a value that should automatically follow the
installed release. Downstream modules may override it deliberately. The numeric
nix-darwin `system.stateVersion` is a separate platform contract.

On personal and work Macs, `sudo` gives Touch ID or Apple Watch 30 seconds,
including during `rebuild`. The dialog shows only the command above Apple’s
standard message. If it’s unanswered, [pam_tid_look](https://github.com/samuelb/pam_tid_look/tree/v0.1.0)
dismisses it and macOS continues to the usual terminal password prompt. Test in
an interactive terminal with `sudo -k -v`: leave the dialog unanswered and
look for `Password:`. No privileged command runs. Set
`dotfiles.sudo.biometricTimeoutSeconds = null;` on a host to restore Apple’s
untimed prompt there. SSH and lock-screen authentication are unchanged.

On Darwin, Home Manager writes `~/.config/1Password/ssh/agent.toml` without
reading any keys from 1Password. Personal Macs offer keys from
`Private` first, then `Homelab`. Work Macs offer keys only from `Work`.
Turn on **Use the SSH Agent** in 1Password’s Developer settings on each Mac.

Nix-managed SSH clients enable agent forwarding except when the enrolled
GitHub key below applies. SSH connections to Rex remote hosts can use the
selected agent for Git and SSH. Only forward to trusted hosts: remote processes
can request signatures from a forwarded agent, but cannot read the private keys.

On personal Macs, SSH and Git use local 1Password unless the Rex terminal has
an active agent forward or the GitHub key below applies. To approve requests
on M1 for the `dotfiles` session on M5, run this on M1 and leave it running:

```sh
rex -S M5 forward ssh-agent --session dotfiles --agent "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
```

Only forward to trusted hosts: anyone running as your M5 user can request
signatures while the forward is active. Stop it with Ctrl-C to use M5’s local
1Password agent again.

On a personal Mac, the first interactive Home Manager activation without
`~/.ssh/id_ed25519_github` offers to enroll this Mac with GitHub. Approve it
only in a trusted terminal. Sign in to `gh` as `markfeinstein` first. If needed,
grant key management with `gh auth refresh -h github.com -s admin:public_key`.
Choose a nonempty passphrase and repeat it when prompted for the login
Keychain. Only the public key goes to GitHub, titled `github-<hostname>`.
A temporary local agent handles Keychain enrollment, never a forwarded one.

On personal Macs, `ssh -T github.com` defaults to GitHub's `git` user. Home
Manager writes the selected identity policy to `~/.ssh/dotfiles-hosts.conf`.
If the private key exists at activation, Apple SSH uses it and the login
Keychain; otherwise it keeps the existing agent fallback. Rebuild after adding,
moving, or removing the key. HTTPS remotes are unchanged. To rotate, revoke
the old public key, move both files aside, rebuild, and verify
`ssh -T github.com` before removing the old files. If registration was
interrupted, inspect `gh ssh-key list` and `~/.ssh/id_ed25519_github.enrolling/`
before retrying.
If registered, move its `key.pub` and `key` to the corresponding unused final
paths; otherwise move the directory aside. A failed upload is never replayed
automatically. If Keychain enrollment failed, enter the passphrase at first use.

To replace the profile defaults on a host, select an item, vault, account, or
any combination of them:

```nix
profile.ssh.onePasswordAgent.keys = [
  {
    item = "GitHub SSH Key";
    vault = "Private";
  }
];
```

An empty selector list leaves `agent.toml` unmanaged. Without that file,
1Password uses its default key selection. The agent remains disabled by default
for non-Darwin Home Manager outputs.

Profiles also own their reusable Obsidian vault inventory:

```nix
profile.obsidian.vaults = [
  {
    name = "personal";
    path = "~/vaults/personal";
  }
];
```

Neovim consumes this inventory for `obsidian.nvim`, and other modules can use the
same list without depending on editor-specific options. The Personal and Work
inventories are fallback defaults. On Darwin, an explicit top-level list replaces
the selected fallback, including an empty list for no vaults. An ordinary direct
Home Manager definition has final precedence when a downstream configuration
intentionally needs its Home Manager value to differ from the inherited Darwin
value. The default `obsidian.nvim` template folder is `8 - Resources/Templates`
within each vault. The shared Neovim configuration enables obsidian.nvim's
metadata cache so existing notes and previously referenced unresolved targets
participate in `[[` completion. The shared module also enables capture and
reference completion for all profiles with `lib.mkDefault`, using
`2 - Notes/Knowledge/Questions` and `2 - Notes/People`. Downstream profiles can
override the folders or disable either feature normally. Details are covered in
[Optional Obsidian capture and reference completion](docs/obsidian-capture.md).

Both profiles default to `github:markfeinstein/dotfiles/main`. Override their
default remote sources independently when a profile should use a downstream
flake:

```sh
export DOTFILES_WORK_FLAKE='github:OWNER/work-dotfiles/main'
```

`DOTFILES_FLAKE` remains a temporary source override. After `rebuild --flake`
successfully validates the selected configuration and account identity, rebuild
persists that profile's source under `~/.config/dotfiles/sources/`; later bare
invocations reuse it. A persisted local `path:` source that is a Git repository
is treated as a local checkout, so bare `rebuild` updates and commits its lock
file before activation. Bootstrap's `--flake` remains a one-run override. The
selected profile is persisted in `~/.config/dotfiles/profile` when chosen
interactively or with `--profile`; `DOTFILES_PROFILE` remains temporary. Host
selection is never persisted because it is derived from the machine unless
explicitly overridden.

## Neovim editing shortcuts

The pinned nightly has native multicursors: `Q` toggles one at the cursor,
`zq*` places one at each match of the current word, and `zq*gvc` changes those
matches together. Use Ctrl-Shift-L to clear them (Ctrl-L navigates panes).
See `:help multicursor`. The statusline echoes a pending count or operator as
you type, then shows the completed motion from Neovim's `CmdAtom` event.

In Visual mode, press `<Space>va` to expand to the parent syntax node and
`<Space>vi` to shrink to a child. These use Neovim's native selection (LSP
fallback without a parser). `an` and `in` still select the next mini.ai text
object. Use `[n` and `]n` to move between nodes, or `[N` and `]N` to extend.

In Visual mode or after an operator, use `<Space>vl` for the current line
without surrounding whitespace and `<Space>vL` for the whole buffer. For
example, `y<Space>vL` yanks all lines. `al` and `il` still target the previous
mini.ai text object.

To use the viewing computer's clipboard in a remote Rex pane, run
`nvim-remote` in Nushell on the remote host, for example `nvim-remote +42 README.md`.
It passes arguments to Neovim and sets `NVIM_REMOTE_CLIPBOARD=1` (OSC 52)
for that invocation only. In Rex → Settings → Terminal → Permissions,
keep clipboard read access set to Ask and approve only trusted requests.
Without the opt-in, Neovim uses the host's normal clipboard provider.

Cmd-F searches the current Neovim buffer in Normal, Insert, or Visual mode.
In other programs it opens Rex Find. Ctrl-Space then `f` always opens Rex Find.

Inside Rex, `gx` and `:Open` send HTTP(S) URLs to the viewing client via
`rex open`, including forwarding `localhost` links back to the editor host.
File paths, other URI schemes, and opening links outside Rex keep Neovim's
normal behavior. The Rex scrollback picker opens on the client too; it has no
background-open mode because the client cannot request that from the browser.

In a Rex pane, Nushell and Zsh set `BROWSER=rex-open` unless you already
chose a browser. Tools that honor `BROWSER` open sign-in links on the viewing
device, and Rex forwards the localhost callback to the machine running the tool.

In a Rex terminal, run `:RexSessionSave work` to opt that editor pane into
[Program Resume](https://www.superlogical.com/rex/docs/features/session-restore).
After a Rex **server** restart, it can reopen the saved files, tabs, splits, and
views. This is an explicit checkpoint, not autosave: unsaved edits and running
`:terminal` jobs are not restored. Use `:RexSessionSave! work` to update it, or
`:RexSessionForget` to clear the pane's resume record without deleting the
checkpoint. You can still open it manually with `nvim -S <checkpoint-file>`.
Only put trusted session scripts in `$XDG_STATE_HOME/nvim/rex-sessions`
(default `~/.local/state/nvim/rex-sessions`); `-S` executes the file.

## Neovim tooling groups

Marksman uses hash-pinned upstream release executables on macOS and Linux,
without compiling Marksman or installing a separate .NET SDK/runtime. Its Nix
package runs a version check after installation. Update the release version and
platform hashes together in `nix/packages/marksman-bin.nix`.

The editor stays on the pinned Neovim nightly. Plugins and Tree-sitter grammars
come from the same pinned nixpkgs **without** the nightly overlay so their
package identities match the upstream binary caches. Most plugins are Lua;
compiled parsers and native plugin components can be downloaded rather than
rebuilt because a check dependency changed. Nix still assembles the selected
plugin/parser links locally, and may build a package if its cache entry is
unavailable from the machine's configured substituters. This does not add or
trust new caches. `checks.<system>.neovim-cached-plugins` exercises the configured
nightly with these packages in an isolated home directory.

Nix gives every store file the same timestamp, so a same-size edit could let
`vim.loader` reuse stale bytecode. The wrapper therefore selects
`stdpath("cache")/luac/<sha256 of the resolved config path>` before `init.lua`
enables the loader. A new config target gets a new cache; restarts and rollbacks
reuse an existing one. Old namespaces are not pruned automatically.
`checks.<system>.neovim-cache-namespace` reproduces the stale-cache bug and
verifies the namespace against real Neovim processes. `vim.loader.path` is an
internal Neovim API, so keep that check passing when updating Neovim.

The `obsidian-nvim` flake input follows
[`markfeinstein/obsidian.nvim` on `main`](https://github.com/markfeinstein/obsidian.nvim/tree/main).
A normal local `rebuild` updates it along with the other inputs. Use
`rebuild --input obsidian-nvim` to update only the plugin, or `--no-update` to
keep the versions in `flake.lock`. Restart Neovim after activation.

Nix builds the Bases worker's dependencies from the same commit's
`package-lock.json` and links them beside the worker. Neovim needs no network
access or `npm install` to load the plugin. Node.js stays on Neovim's wrapped
PATH even when web tooling is disabled. `checks.<system>.obsidian-bases` checks
the plugin source and runs the packaged worker through the configured Neovim.
The `obsidian-capture` check covers capture and reference integration.

Neovim's wrapped runtime keeps core editor dependencies separate from optional
Go, Rust, web, infrastructure, SQL, and document-rendering tool groups. All
groups remain enabled by default so existing profiles preserve their current
behavior. Profiles and downstream modules can reduce their closure by disabling
groups whose tools come from project development shells instead:

```nix
dotfiles.neovim.tooling = {
  documents.enable = false;
  rust.enable = false;
  sql.enable = false;
};
```

Disabling a group also removes its configured formatters, linters, and language
servers from Neovim's active configuration.

## Personalization

The standalone outputs intentionally use my public name, email address, and
login name from `nix/modules/profile.nix`. Bootstrap verifies that the
selected output matches the current account, so forks should override
`profile.user` before using those outputs on another account.

All Darwin configurations enable the fixed Space 1-9 Yabai assignments. The
native configuration is intentionally strict, so provision nine ordinary macOS
Spaces before activating any managed Mac.

Personal and work Macs use the signed nightly pinned by the Yabai input,
or the signed release before the first nightly. Neither profile requires a
local Yabai checkout. To stay on signed releases, set
`dotfiles.yabai.installSource = "release";` in your Darwin configuration.

For development only, a machine-specific Darwin configuration can opt in with
`dotfiles.yabai.installSource = "local";`. With that setting, `rebuild --repo`
builds the latest committed `main` from `~/dev/yabai/main` without recording the
path in `flake.lock`. The ad-hoc signed app may need a separate Accessibility
grant.

Personal Macs share the MX Master 3 settings. To use another mouse, override
`dotfiles.openlogi.deviceId` in Home Manager with its `unit:` identifier.
Set `dotfiles.openlogi.enable = false;` there to manage the mouse settings locally.

A downstream repository can add private or organization-specific hosts by
composing the exported profile module with its own host module:

```nix
# flake.nix in a downstream repository
{
  inputs = {
    dotfiles.url = "github:markfeinstein/dotfiles/main";
    nixpkgs.follows = "dotfiles/nixpkgs";
    nix-darwin.follows = "dotfiles/nix-darwin";
  };

  outputs = {
    dotfiles,
    nix-darwin,
    ...
  }: {
    darwinConfigurations.work-mac = nix-darwin.lib.darwinSystem {
      modules = [
        dotfiles.darwinModules.work
        ./hosts/work-mac.nix
      ];
    };
  };
}
```

```nix
# hosts/work-mac.nix
{config, ...}: {
  networking.hostName = "work-mac";

  home-manager.users.${config.profile.user.username}.imports = [
    ./work-home.nix
  ];
}
```

The downstream host can add packages, services, identity overrides, MCP trust
policy, and Home Manager modules without changing the reusable work profile.
Commit the downstream lock file and select the source and host independently:

```sh
export DOTFILES_WORK_FLAKE='git+ssh://git@github.com/OWNER/work-dotfiles.git'
rebuild doctor --profile work --host work-mac --remote
```

Bootstrap accepts the same profile/source/host split.

Home Assistant MCP metadata is project configuration and is checked into the
Home Automation repository as `.pi/mcp.json`; `.pi` runtime state remains
ignored. Endpoint and OAuth client metadata may be tracked, while Pi keeps OAuth
tokens in its separate credential store.

No separate Home Assistant MCP permission pin is installed by this repository,
so the permission extension prompts before its calls.

Every profile pins the public Rex docs endpoint as the `superlogical` server.
A trust policy can also name exact tools as reads for servers that omit
`readOnlyHint` metadata:

```nix
dotfiles.pi.mcpPermissions.trustedServers.example = {
  exactUrl = "https://mcp.example.com/v2/mcp";
  readOnlyTools = [ "getPage" "search" ];
};
```

The list applies only while the endpoint matches its pin. It never overrides an
explicit `readOnlyHint: false` or `destructiveHint: true`, and it does not accept
wildcards; list future read tools individually after checking their contract.

Pi hides superseded model families (Claude 4, GPT-4, the `o` series, and GPT-5
through 5.4) from model selection and cycling. The list is rendered as one
blocking `enabledModels` glob, so newly released models appear without an edit.
Profiles can replace the shared ID globs, hide a whole provider, or hide exact
IDs only on a particular provider:

```nix
dotfiles.pi.hiddenModels.providers = [ "claude-code" ];
dotfiles.pi.hiddenModels.idsByProvider.openai-codex = [ "gpt-5.6-sol" "gpt-5.6-terra" ];
```

To show every model, clear `hiddenModels.ids`, `hiddenModels.providers`, and
`hiddenModels.idsByProvider`. An explicit `dotfiles.pi.settings.enabledModels`
replaces the generated glob.

Optional Pi extensions are off by default. A profile can enable the pinned
provider usage dashboard (`@mturley/pi-usage-extension`, unpacked from its npm
tarball without install scripts):

```nix
dotfiles.pi.usageDashboard.enable = true;
```

Profiles with a Claude Code subscription can make `pi-claude-bridge` the default
provider for fresh sessions and subagent roles with
`dotfiles.pi.claudeBridge.enable = true`. See
[Claude Bridge preset](docs/pi-claude-bridge.md).
Both profiles compact with [pi-grounded-compaction](docs/pi-compaction.md):
OpenAI models on the personal profile, Claude or Gemini on the work profile.
The optional [hash-edit extension](docs/pi-hash-edit.md) adds stale-safe,
line-hash-anchored reads and writes without replacing Pi's normal `edit` tool.

## Install

Run the standalone bootstrap directly from a reviewed revision:

```sh
curl -fsSL https://raw.githubusercontent.com/markfeinstein/dotfiles/main/bin/bootstrap \
  | /bin/sh -s -- --profile personal
```

Omit `--profile` to choose interactively. On macOS, bootstrap uses a matching
host output when one exists and otherwise falls back to the selected profile
output. Use `--host NAME` only to require an exact output.

Bootstrap accepts an existing compatible Nix installation, installs Determinate
Nix when Nix is absent, and activates the selected nix-darwin or Home Manager
profile. On macOS it first installs Apple's Command Line Tools through
`softwareupdate` when no usable developer directory and SDK are available. The
macOS Nix package signature is checked against Determinate Systems' signing team;
Linux uses a versioned installer binary with a pinned SHA-256. On macOS,
bootstrap reads Rex's Sparkle feed and installs its latest signed snapshot only
when neither `Rex.app` nor `Rex Beta.app` is already installed with the official
signature. Nix configures Rex but does not own its application bundle; Rex's
built-in updater owns the installed version. Bootstrap does not clone the
repository or provision credentials. To run only the idempotent Rex installer,
pass `--install-rex-only`. A private downstream flake can be selected on a fresh
machine with `--flake` and accessed with an interactively supplied token:

```sh
curl -fsSL https://raw.githubusercontent.com/markfeinstein/dotfiles/main/bin/bootstrap \
  | /bin/sh -s -- --profile work \
      --flake github:OWNER/work-dotfiles/main --auth-github
```

Closing the last tab leaves the session in the sidebar. Open a new tab to
use it again, or close the session explicitly to remove it. Press Cmd-Shift-T
to undo a close within five minutes.

The Rex web client origin allowlist is empty. On an existing installation,
restart the Rex server after activation for the change to take effect.

New Rex sessions start in `~/dev` through Settings → Terminal → New Sessions →
Default Folder. Rex falls back to the host's home directory if the folder is
missing. Nushell no longer changes directories on startup, so a split or scratch
terminal opened from home stays there.

Rex 1.0 uses separate inactive-pane content and surface opacity controls;
both default to 70%. Change them under Settings → Interface. To summon a
terminal over other apps, record a global Quick Terminal shortcut in Settings
→ Shortcuts. This is separate from the per-session scratch terminal on Cmd-backtick.

## Rex pickers

Rex shows the available keys automatically after Ctrl-Space. Press
Ctrl-Space again or press `h` to open the full key hints panel without
ending the sequence.

Press Ctrl-Space then Shift-K to open the SSH key manager in a floating
terminal. The **Manage SSH Keys…** command-palette action opens the same float.
In native list search fields, Ctrl-J and Ctrl-K move the highlight down and
up. Outside those lists they still navigate panes.

Ctrl-Space then `r` enters resize mode. Arrows resize a tiled or floating
pane; hold Shift for a larger step. Option-arrow moves a floating pane
without resizing it. Press `=` to balance splits, or Enter or Escape to exit.

Ctrl-Space then `w` switches worktrees; use `W` to create one. Both actions
run `git-project` on the session host, which needs Bash, jq and Nushell on
its PATH. A failed remote request never falls back to the local machine.

Press <kbd>Ctrl</kbd>+<kbd>Space</kbd> then <kbd>?</kbd> (or run
`rex do rex_docs_picker`) for a native picker of three public reference pages.
From the command palette, choose **Rex Docs: Custom UI**, **Rex Docs: Server
API**, or **Rex Docs: CLI Reference** to open the page directly. Use these
rather than **Open Rex Documentation…** in the palette: closing the palette
can cancel the nested prompt.
Native prompts appear on every eligible connected Rex app; keep passwords and
history in their existing terminal pickers.

Agents can ask you a question on every connected Rex app, including your phone,
with `rex do ask_user question="…"`. Add `options='["Yes","No"]'` for a list,
`allow_other=true` to also accept typed text, `multiple=true` for several
choices, and `timeout=` (seconds, 300 by default). The JSON result has
`status` (`answered`, `cancelled`, `timeout`, `no_client`, `busy`,
`unsupported`, or `failed`) and, when answered, `answer`. Never put secrets in
the question.

OpenCode questions use its standard question interface rather than the Rex
picker.

<kbd>Ctrl</kbd>+<kbd>Space</kbd> then <kbd>W</kbd> lists every worktree that
`git-project` knows under `~/dev`, with the current project first. Choosing one
goes to a tab already in that worktree (plain tabs before agent tabs) or opens a
new tab there. <kbd>Ctrl</kbd>+<kbd>Space</kbd> then <kbd>Shift</kbd>+<kbd>W</kbd>
picks a project, asks for a branch, creates the worktree with `git-project
worktree`, and opens it. Worktree paths and branch names appear on every
connected Rex app.

<kbd>Cmd</kbd>+<kbd>K</kbd> opens Rex's native session switcher.
<kbd>Cmd</kbd>+<kbd>L</kbd> returns to the previous session.

<kbd>Ctrl</kbd>+<kbd>Space</kbd> then <kbd>G</kbd> opens lazygit.

<kbd>Ctrl</kbd>+<kbd>Space</kbd> then <kbd>U</kbd> opens the URL picker for the
live terminal screen only, not older output you scrolled up to. Use
<kbd>Shift</kbd>+<kbd>Y</kbd> after the prefix to copy a live-screen link instead.

<kbd>Cmd</kbd>+<kbd>U</kbd> lists the HTTP(S) links in the focused pane's newest
20,000 lines, newest first, including clickable terminal links, and opens the
one you choose; <kbd>Ctrl</kbd>+<kbd>Space</kbd> then <kbd>Y</kbd> copies it instead.
Rex's palette has a fixed width, so rows drop `https://` and `www.` and cut long
links in the middle, keeping the host and the end; opening or copying always uses
the full link, but typing filters only on the text shown. The list appears on
every connected Rex app, so a token in a link reaches those devices too.

<kbd>Cmd</kbd>+<kbd>M</kbd> in a Pi pane (or `/rex-model` in Pi) opens Pi's
floating model picker. Wide panes show provider, context and output sizes,
abilities, and input/output prices; narrower panes show fewer details. It lists
Pi's `enabledModels` when the profile sets them, and every available model
otherwise. It has no scope toggle or catalog refresh.

The managed picker floats use the close watcher, not an exiting terminal
process, to restore the originating pane. When the watcher is disabled or
cannot establish who owned focus, Rex's normal close behavior wins.

## Repository safety

Local build outputs, editor artifacts, environment files, and common credential
files are excluded by `.gitignore`. This repository extends Gitleaks' default
rule set through `.gitleaks.toml`; downstream repositories without that file use
the default Gitleaks policy. `rebuild update` and `rebuild switch` scan staged
content before committing it.

Scan the complete reachable history manually with:

```sh
nix shell --inputs-from . nixpkgs#gitleaks \
  -c gitleaks git --config .gitleaks.toml --redact .
```

GitHub Actions repeats that scan and also evaluates every exported Home Manager
and nix-darwin configuration, checks Nix formatting, validates the workflow,
and runs ShellCheck.

## GitHub login for flake updates

On each local personal flake update, `rebuild` reads the saved github.com
login once from `gh`, ignoring `GH_TOKEN` and `GITHUB_TOKEN`. It overwrites
`github/nix-api-token` in `pass` with **all the login's permissions** and
passes the same value directly to `nix flake update` without decrypting it.
Check the active account with `gh auth status`. To keep a separate token,
set `DOTFILES_NIX_GITHUB_TOKEN_ENTRY` to a different entry; like work profiles,
this skips `gh` and never writes to `pass`.

On first use with an empty profile store, the installed `rebuild` or
`import-gh-nix-token` asks before initializing `pass`. Confirm the fingerprint
of your single encryption key, or, on a new machine, approve generating a
two-year GPG key and enter a strong passphrase in pinentry. Back up the
private key and revocation certificate yourself. With multiple keys, choose
one explicitly using `pass init <fingerprint>`. Setup never runs during Nix
evaluation or activation and skips noninteractive sessions.

If you decline, or saving fails, the update warns and uses the login directly.
If no saved login is available, `rebuild` tries the existing pass entry, then the
configured 1Password reference if the entry is absent. Logging out of `gh`
doesn't remove the copy. Use `pass rm github/nix-api-token` to remove it or
`import-gh-nix-token --replace` to refresh it manually.

Remote builds, dry runs and `--no-update` skip this credential sync.

## Local workflow

From a checkout:

```sh
./bin/rebuild doctor --profile personal --repo "$PWD"
./bin/rebuild update --profile personal --repo "$PWD" --no-update
./bin/rebuild switch --profile personal --repo "$PWD" --no-update
```

`update` may stage, format, build, and commit managed changes but does not
activate them. Partially staged managed files, including `flake.lock`, are
promoted to their complete working-tree state before the review prompt.
The final pre-commit review asks again only when something other than
`flake.lock` and release-tag url moves changed after the initial review.
`switch` additionally activates the exact built output and can change native
applications, macOS policy, services, and other runtime state.
