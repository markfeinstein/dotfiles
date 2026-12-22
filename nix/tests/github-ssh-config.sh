#!/usr/bin/env bash
set -euo pipefail
HOME=$(mktemp -d "$PWD/home.XXXXXX")
export HOME
unset REX_BLOCK SSH_AUTH_SOCK
mkdir -p "$HOME/.ssh"
printf 'Match host github.com user git\n IdentityFile ~/.ssh/bookmark.pub\nHost example.org\n IdentityFile ~/.ssh/other.pub\n' >"$HOME/bookmarks"
ssh=$1
select_config=$2
activate() {
  "$select_config" "$HOME/state/ssh-config" "$@"
  if ! grep -qx 'Host github.com' "$HOME/state/ssh-config"; then
    echo 'FAIL: activation did not select a complete SSH config' >&2
    exit 1
  fi
  if grep -Eq 'dotfiles-hosts\.conf|^Match host github\.com .*exec ' "$HOME/state/ssh-config"; then
    echo 'FAIL: SSH still uses a separate GitHub config or an SSH-time key check' >&2
    exit 1
  fi
  [[ -L $HOME/state/ssh-config ]]
  # Keep the selected config, but give its external includes only fixture files.
  sed -e "s|[^\"[:space:]]*/rex/ssh_config|$HOME/rex-config|g" \
    -e "s|[^\"[:space:]]*/\.ssh/config.local|$HOME/local-config|g" \
    -e "s|~/.ssh/1Password/config|$HOME/bookmarks|g" "$HOME/state/ssh-config" >"$HOME/config"
}
effective() { "$ssh" -G -T -F "$HOME/config" "$1"; }
identities() { grep '^identityfile ' | cut -d' ' -f2-; }
activate
fallback=$(effective github.com)
if ! grep -qx 'user git' <<<"$fallback"; then
  echo "FAIL: bare ssh github.com selects $(grep '^user ' <<<"$fallback"), expected user git" >&2
  exit 1
fi
grep -q '^identityagent .*1password' <<<"$fallback"
[[ $(identities <<<"$fallback") == \~/.ssh/bookmark.pub ]]
[[ $(effective git@github.com) == "$fallback" ]]
printf '%s\n' "#!$BASH" 'exit 1' >"$HOME/mock-failed-enroll"
chmod +x "$HOME/mock-failed-enroll"
activate "$HOME/mock-failed-enroll"
[[ $(effective github.com) == "$fallback" ]]
printf 'Host github.com example.org\n IdentityFile ~/.ssh/from-rex.pub\n IdentityAgent /fixture-rex-agent\n ForwardAgent yes\n' >"$HOME/rex-config"
printf 'Host github.com example.org\n IdentityFile ~/.ssh/from-local.pub\n IdentityAgent /fixture-local-agent\n' >"$HOME/local-config"
fallback=$(effective github.com)
grep -q '^identityagent /fixture-rex-agent$' <<<"$fallback"
[[ $(identities <<<"$fallback") == $'~/.ssh/from-rex.pub\n~/.ssh/from-local.pub\n~/.ssh/bookmark.pub' ]]
key=$HOME/.ssh/id_ed25519_github
# The mock reads HOME when the activation runs it.
# shellcheck disable=SC2016
printf '%s\n' "#!$BASH" 'echo fixture >"$HOME/.ssh/id_ed25519_github"' >"$HOME/mock-enroll"
chmod +x "$HOME/mock-enroll"
activate "$HOME/mock-enroll"
[[ -s $key ]]
github=$(effective github.com)
if ! grep -q '^identityagent none$' <<<"$github" ||
  ! grep -q '^forwardagent no$' <<<"$github" ||
  ! grep -q '^identitiesonly yes$' <<<"$github" ||
  ! grep -qx 'user git' <<<"$github" ||
  [[ $(identities <<<"$github") != \~/.ssh/id_ed25519_github ]]; then
  echo 'FAIL: an earlier include overrides enrolled GitHub policy' >&2
  grep -E '^(identityagent|identityfile|forwardagent|identitiesonly) ' <<<"$github" >&2
  exit 1
fi
other=$(effective example.org)
grep -q '^identityagent /fixture-rex-agent$' <<<"$other"
grep -q '^forwardagent yes$' <<<"$other"
[[ $(identities <<<"$other") == $'~/.ssh/from-rex.pub\n~/.ssh/from-local.pub\n~/.ssh/other.pub' ]]
mv "$key" "$key.saved"
ln -s "$key.saved" "$key"
activate
[[ $(effective github.com) == "$fallback" ]]
echo 'PASS: one complete SSH config selects the key in the same activation that enrolls it, or keeps fallback'

ln -s "$HOME/unrelated" "$HOME/foreign-link"
if "$select_config" "$HOME/foreign-link"; then
  echo 'FAIL: activation replaced an unrelated symlink' >&2
  exit 1
fi
[[ $(readlink "$HOME/foreign-link") == "$HOME/unrelated" ]]
ln -s "$(readlink "$HOME/state/ssh-config")"$'\n' "$HOME/newline-link"
if "$select_config" "$HOME/newline-link"; then
  echo 'FAIL: activation treated a link with a trailing newline as its own' >&2
  exit 1
fi
unlink "$key"
# The mock creates a regular file at the destination while enrollment is open.
# shellcheck disable=SC2016
printf '%s\n' "#!$BASH" 'echo preserve >"$HOME/enrollment-collision"' >"$HOME/mock-collision"
chmod +x "$HOME/mock-collision"
if "$select_config" "$HOME/enrollment-collision" "$HOME/mock-collision"; then
  echo 'FAIL: activation replaced a file created during enrollment' >&2
  exit 1
fi
[[ ! -L $HOME/enrollment-collision && $(<"$HOME/enrollment-collision") == preserve ]]
echo 'PASS: activation preserves unowned config paths even when they appear during enrollment'
