# Personal Darwin Home Manager activation only. Never send a private key to
# the current agent: SSH_AUTH_SOCK may be a forward to a different Mac.
set -euo pipefail
umask 077
key=$HOME/.ssh/id_ed25519_github
stage=$key.enrolling
defer() { printf 'GitHub SSH: %s\n' "$1" >&2; exit 0; }

[[ ! -e $key && ! -L $key ]] || exit 0
[[ ! -e $key.pub && ! -L $key.pub ]] || defer "Move the leftover $key.pub aside before enrolling."
[[ ! -e $stage && ! -L $stage ]] || defer "Check $stage and GitHub's SSH keys before retrying."
printf 'Create an encrypted key for this Mac and register it with markfeinstein on GitHub? [y/N] ' >&2
IFS= read -r answer || exit 0
[[ $answer == [yY] ]] || exit 0

# Only the saved github.com login, never a token inherited from a shell or CI.
set +x
unset GH_TOKEN GITHUB_TOKEN GH_DEBUG SSH_ASKPASS SSH_ASKPASS_REQUIRE
export GH_HOST=github.com GH_PROMPT_DISABLED=1
check_login() {
  local login
  login=$(timeout 15s gh api user --jq .login) || defer 'Check gh auth status and network access.'
  [[ $login == markfeinstein ]] || defer 'Select the markfeinstein account in gh first.'
}
check_login

# The directory is also an exclusive lock. Never replace an existing key.
mkdir -p "$HOME/.ssh"
mkdir "$stage" || defer "Check $stage before retrying."
trap 'rm -f "$stage/key" "$stage/key.pub"; rmdir "$stage"' EXIT
[[ ! -e $key && ! -L $key ]] || exit 0
host=$(uname -n)
title=github-${host%%.*}
/usr/bin/ssh-keygen -q -t ed25519 -C "$title" -f "$stage/key" || defer 'Key generation cancelled.'
if /usr/bin/ssh-keygen -y -P '' -f "$stage/key" >/dev/null 2>&1; then
  defer 'A nonempty passphrase is required. Try again on the next rebuild.'
fi

register_key() {
  # Snapshot the active saved credential, then use it for both verification
  # and upload so a concurrent gh auth switch cannot redirect registration.
  local saved_token
  if ! saved_token=$(timeout 15s gh auth token --hostname github.com --no-refresh) || [[ -z $saved_token ]]; then
    defer 'Check your saved github.com login in gh auth status.'
  fi
  GH_TOKEN=$saved_token check_login
  # Once the request starts, an interruption may mean the key is already
  # registered. Retain the encrypted pair for reconciliation, not a receipt.
  trap - EXIT
  GH_TOKEN=$saved_token timeout 30s gh ssh-key add "$stage/key.pub" --title "$title" ||
    defer "Registration unconfirmed. Check gh ssh-key list and $stage before retrying."
}
register_key
link "$stage/key.pub" "$key.pub"
link "$stage/key" "$key"
rm "$stage/key.pub" "$stage/key"
rmdir "$stage"

printf 'Re-enter the passphrase to save it in your login Keychain.\n' >&2
/usr/bin/ssh-agent /usr/bin/ssh-add --apple-use-keychain "$key" ||
  defer 'Key registered. Enter its passphrase at first SSH use to save it in Keychain.'
