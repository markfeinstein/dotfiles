#!/usr/bin/env bash
set -euo pipefail
trap 'echo "Failed on line $LINENO"' ERR

importer=$1
export PASSWORD_STORE_DIR="$PWD/store"
export GH_TOKEN=EXAMPLE_OVERRIDE GITHUB_TOKEN=EXAMPLE_OVERRIDE
mkdir -p "$PASSWORD_STORE_DIR/github"
entry="$PASSWORD_STORE_DIR/github/nix-api-token.gpg"

# Test the installed wrapper without reading any login or invoking GPG.
gh() {
  [[ "$*" == 'auth token --hostname github.com' && -z ${GH_TOKEN+x}${GITHUB_TOKEN+x} ]] || return 1
  printf '%s\n' "${result-EXAMPLE_TOKEN}"
  return "${status-0}"
}
pass() {
  [[ "$*" == 'insert --multiline --force github/nix-api-token' ]] || return 1
  if printenv token >/dev/null; then return 1; fi
  cat > "$PASSWORD_STORE_DIR/github/nix-api-token.gpg"
}
export -f gh pass

reject() {
  if "$importer" "$@" >log 2>&1; then
    echo "Unexpected import success: $*" >&2
    exit 1
  fi
  ! grep -q EXAMPLE log || exit 1
}

reject
echo EXAMPLE_RECIPIENT > "$PASSWORD_STORE_DIR/.gpg-id"
reject --unknown
status=1 reject
result='' reject
result=$'invalid\noutput' reject
[[ ! -e "$entry" ]]

"$importer" >log 2>&1
[[ $(<"$entry") == EXAMPLE_TOKEN ]]
! grep -q EXAMPLE log || exit 1
result=EXAMPLE_NEW reject
status=1 reject --replace
[[ $(<"$entry") == EXAMPLE_TOKEN ]]
result=EXAMPLE_NEW "$importer" --replace >log 2>&1
[[ $(<"$entry") == EXAMPLE_NEW ]]
echo 'GitHub login import and replacement checks passed'
