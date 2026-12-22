#!/usr/bin/env bash
set -euo pipefail
HOME=$(mktemp -d "$PWD/home.XXXXXX")
export HOME
unset REX_BLOCK SSH_AUTH_SOCK
mkdir -p "$HOME/.ssh"
# Keep the managed include directives in place, but give them only fixture files.
sed -e "s|[^\"[:space:]]*/rex/ssh_config|$HOME/rex-config|g" \
  -e "s|[^\"[:space:]]*/.ssh/config.local|$HOME/local-config|g" \
  -e "s|~/.ssh/1Password/config|$HOME/bookmarks|g" "$1" >"$HOME/config"
printf 'Host github.com\n IdentityFile ~/.ssh/bookmark.pub\nHost example.org\n IdentityFile ~/.ssh/other.pub\n' >"$HOME/bookmarks"
ssh=$2
effective() { "$ssh" -G -T -F "$HOME/config" "git@$1"; }
identities() { grep '^identityfile ' | cut -d' ' -f2-; }
fallback=$(effective github.com)
grep -q '^identityagent .*1password' <<<"$fallback"
[[ $(identities <<<"$fallback") == \~/.ssh/bookmark.pub ]]
printf 'Host github.com example.org\n IdentityFile ~/.ssh/from-rex.pub\n IdentityAgent /fixture-rex-agent\n ForwardAgent yes\n' >"$HOME/rex-config"
printf 'Host github.com example.org\n IdentityFile ~/.ssh/from-local.pub\n IdentityAgent /fixture-local-agent\n' >"$HOME/local-config"
fallback=$(effective github.com)
grep -q '^identityagent /fixture-rex-agent$' <<<"$fallback"
[[ $(identities <<<"$fallback") == $'~/.ssh/from-rex.pub\n~/.ssh/from-local.pub\n~/.ssh/bookmark.pub' ]]
echo fixture >"$HOME/.ssh/id_ed25519_github"
github=$(effective github.com)
if ! grep -q '^identityagent none$' <<<"$github" ||
  ! grep -q '^forwardagent no$' <<<"$github" ||
  ! grep -q '^identitiesonly yes$' <<<"$github" ||
  [[ $(identities <<<"$github") != \~/.ssh/id_ed25519_github ]]; then
  echo 'FAIL: an earlier include overrides enrolled GitHub policy' >&2
  grep -E '^(identityagent|identityfile|forwardagent|identitiesonly) ' <<<"$github" >&2
  exit 1
fi
other=$(effective example.org)
grep -q '^identityagent /fixture-rex-agent$' <<<"$other"
grep -q '^forwardagent yes$' <<<"$other"
[[ $(identities <<<"$other") == $'~/.ssh/from-rex.pub\n~/.ssh/from-local.pub\n~/.ssh/other.pub' ]]
echo 'PASS: enrolled GitHub excludes other keys and agents; fallback preserves include order'
