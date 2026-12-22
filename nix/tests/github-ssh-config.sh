#!/usr/bin/env bash
set -euo pipefail
if grep -Eq '^Match host github\.com .*exec ' "$1"; then
  echo 'FAIL: SSH still runs a GitHub key check when evaluating its config' >&2
  exit 1
fi
HOME=$(mktemp -d "$PWD/home.XXXXXX")
export HOME
unset REX_BLOCK SSH_AUTH_SOCK
mkdir -p "$HOME/.ssh"
sed "s|~/.ssh/dotfiles-hosts\.conf|$HOME/hosts.conf|g" "$1" >"$HOME/config"
printf 'Match host github.com user git\n IdentityFile ~/.ssh/bookmark.pub\nHost example.org\n IdentityFile ~/.ssh/other.pub\n' >"$HOME/bookmarks"
ssh=$2
select_hosts=$3
activate() {
  "$select_hosts" "$HOME/state/ssh-hosts.conf"
  # Keep the selected fragment, but give its includes only fixture files.
  sed -e "s|[^\"[:space:]]*/rex/ssh_config|$HOME/rex-config|g" \
    -e "s|[^\"[:space:]]*/\.ssh/config.local|$HOME/local-config|g" \
    -e "s|~/.ssh/1Password/config|$HOME/bookmarks|g" "$HOME/state/ssh-hosts.conf" >"$HOME/hosts.conf"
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
printf 'Host github.com example.org\n IdentityFile ~/.ssh/from-rex.pub\n IdentityAgent /fixture-rex-agent\n ForwardAgent yes\n' >"$HOME/rex-config"
printf 'Host github.com example.org\n IdentityFile ~/.ssh/from-local.pub\n IdentityAgent /fixture-local-agent\n' >"$HOME/local-config"
fallback=$(effective github.com)
grep -q '^identityagent /fixture-rex-agent$' <<<"$fallback"
[[ $(identities <<<"$fallback") == $'~/.ssh/from-rex.pub\n~/.ssh/from-local.pub\n~/.ssh/bookmark.pub' ]]
key=$HOME/.ssh/id_ed25519_github
echo fixture >"$key"
# The file appearing does not change SSH policy until the next activation.
[[ $(effective github.com) == "$fallback" ]]
activate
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
echo 'PASS: bare GitHub SSH uses git and activation selects the local key or agent fallback'
