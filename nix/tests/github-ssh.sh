#!/usr/bin/env bash
# This fixture never calls GitHub, an agent, or Keychain.
set -euo pipefail
script=$1
HOME=$(mktemp -d "$PWD/fixture.XXXXXX")
export HOME GH_TOKEN=ignored GITHUB_TOKEN=also-ignored SSH_AUTH_SOCK=forwarded
mkdir -p "$HOME/.ssh"
key=$HOME/.ssh/id_ed25519_github
calls=$HOME/calls
switched=$HOME/switched-account
touch "$calls"

timeout() {
  [[ $2 == gh ]] || exit 89
  shift 2
  [[ -z ${GITHUB_TOKEN-} && $GH_HOST == github.com ]] || exit 90
  local active=${LOGIN-markfeinstein}
  if [[ -e $switched ]]; then active=other; fi
  local authenticated=${GH_TOKEN-EXAMPLE_TOKEN_for_$active}
  case "$1" in
    auth)
      [[ -z ${GH_TOKEN+x} && $* == 'auth token --hostname github.com --no-refresh' ]] || exit 90
      if [[ -z ${NO_SAVED_TOKEN-} ]]; then echo "$authenticated"; fi ;;
    api)
      echo lookup >>"$calls"
      if [[ -n ${SWITCH_AFTER_VERIFY-} && $(<"$calls") == *$'generate\nlookup' ]]; then
        touch "$switched"
      fi
      echo "${authenticated#EXAMPLE_TOKEN_for_}" ;;
    ssh-key)
      [[ $2 == add && $3 == *.pub && $(<"$3") == public && $4 == --title && $5 == github-* ]] || exit 91
      if [[ $authenticated != EXAMPLE_TOKEN_for_markfeinstein ]]; then
        echo 'FAIL: public-key upload used a different account than the final check' >&2
        exit 91
      fi
      echo upload >>"$calls"
      [[ -z ${FAIL_UPLOAD-} ]] ;;
    *) exit 92 ;;
  esac
}
ssh-keygen() {
  if [[ $1 == -y ]]; then [[ -n ${BLANK-} ]]; return; fi
  while [[ $1 != -f ]]; do shift; done
  if [[ -n ${SWITCH_ACCOUNT-} ]]; then LOGIN=other; fi
  echo generate >>"$calls"
  echo fixture >"$2"
  echo public >"$2.pub"
}
ssh-agent() {
  [[ $1 == /usr/bin/ssh-add && $2 == --apple-use-keychain && $3 == "$key" && -s $3 ]] || exit 93
  [[ -z ${GH_TOKEN+x} ]] || exit 93
  echo keychain >>"$calls"
}
# Use shell functions in place of macOS binaries, also on Linux builders.
enroll() (
  # shellcheck disable=SC1090
  source <(sed -e 's|/usr/bin/ssh-keygen|ssh-keygen|g' -e 's|/usr/bin/ssh-agent|ssh-agent|g' "$script")
)
enroll <<<n
[[ ! -s $calls && ! -e $key ]]
LOGIN=other enroll <<<y
[[ $(<"$calls") == lookup && ! -e $key ]]
: >"$calls"
BLANK=yes enroll <<<y
[[ ! -e $key && $(<"$calls") == $'lookup\ngenerate' ]]
: >"$calls"
SWITCH_ACCOUNT=yes enroll <<<y
[[ ! -e $key && $(<"$calls") == $'lookup\ngenerate\nlookup' ]]
: >"$calls"
NO_SAVED_TOKEN=yes enroll <<<y
[[ ! -e $key && ! -e $key.enrolling && $(<"$calls") == $'lookup\ngenerate' ]]
: >"$calls"
SWITCH_AFTER_VERIFY=yes enroll <<<y
[[ -e $switched ]]
rm "$switched"
[[ $(<"$calls") == $'lookup\ngenerate\nlookup\nupload\nkeychain' ]]
[[ $(<"$key") == fixture && $(<"$key.pub") == public ]]
: >"$calls"
enroll <<<y
[[ ! -s $calls && $(<"$key") == fixture ]]
mv "$key" "$key.saved"
enroll <<<y
[[ ! -s $calls && $(<"$key.pub") == public ]]
mv "$key.pub" "$key.saved.pub"
ln -s "$key.missing" "$key"
enroll <<<y
[[ ! -s $calls && -L $key ]]
unlink "$key"
FAIL_UPLOAD=yes enroll <<<y
[[ ! -e $key && ! -e $key.pub && $(<"$calls") == $'lookup\ngenerate\nlookup\nupload' ]]
: >"$calls"
enroll <<<y
[[ ! -s $calls && ! -e $key ]]
echo 'PASS: consent, saved account pinned through upload, encryption, enrollment, no-op, no clobber, ambiguous upload'
