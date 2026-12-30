#!/usr/bin/env bash
set -euo pipefail

rebuild=$1
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
export HOME="$root/home"
export DOTFILES_PROFILE=work DOTFILES_HOST=testhost
mkdir -p "$HOME/.ssh" "$root/bin"
printf '#!%s\n' "$BASH" >"$root/bin/nix"
cat >>"$root/bin/nix" <<'STUB'
case "$*" in
  *--apply*) printf 'testhost\nwork\n' ;;
  *profile.name*) echo work ;;
  *primaryUser* | *home.username*) id -un ;;
  *homeDirectory* | *.home) echo "$HOME" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$root/bin/nix"
export PATH="$root/bin:$PATH"

output=$("$BASH" "$rebuild" --remote --dry-run --sync-ssh-keys)
grep -Fq 'Would refresh a pending 1Password SSH export' <<<"$output"
if "$BASH" "$rebuild" update --sync-ssh-keys >"$root/error" 2>&1; then
  echo 'SSH key sync accepted outside switch mode' >&2
  exit 1
fi
grep -Fq 'valid only for switch' "$root/error"

# Test the post-switch hook with a fake importer, without activating a host.
functions=$(awk '/^sync_local_ssh_keys\(\) \{/,/^\}/' "$rebuild")
[[ -n "$functions" ]]
eval "$functions"
fail() { printf '%s\n' "$*" >&2; exit 1; }
printf '#!%s\nprintf "%%s\\n" "$@" >"$HOME/sync-called"\n' "$BASH" >"$HOME/.ssh/onepassword-export-sync"
chmod +x "$HOME/.ssh/onepassword-export-sync"
sync_ssh_keys=0
sync_local_ssh_keys
[[ ! -e "$HOME/sync-called" ]]
"$BASH" "$rebuild" --remote --dry-run --sync-ssh-keys >/dev/null
[[ ! -e "$HOME/sync-called" ]]
sync_ssh_keys=1
sync_local_ssh_keys
[[ $(<"$HOME/sync-called") == --sync ]]
echo 'rebuild SSH export: ok'
