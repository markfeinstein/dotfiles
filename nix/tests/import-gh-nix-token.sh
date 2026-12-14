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
# Called by the importer subprocess through export -f below.
# shellcheck disable=SC2329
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

# Exercise the interactive setup body with synthetic GPG status records.
setup=$2
identity="Example (Password Store)"
store="$PWD/empty"
export PASSWORD_STORE_DIR="$store"
mkdir "$store"
fingerprint_fixture=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
gpg() {
  case "$*" in
    '--batch --with-colons --list-secret-keys') printf '%s\n' "${keys:-}" ;;
    "--yes --status-fd 1 --quick-generate-key $identity default default 2y")
      echo generated >>calls
      printf '[GNUPG:] KEY_CREATED B %s\n' "$fingerprint_fixture" ;;
    *) return 1 ;;
  esac
}
pass() {
  [[ "$*" == "init $fingerprint_fixture" ]] || return 1
  printf '%s\n' "$2" >"$store/.gpg-id"
}
# shellcheck disable=SC1090
initialize() ( source "$setup" )
if initialize <<<n; then exit 1; fi
[[ ! -e calls && ! -e "$store/.gpg-id" ]]
initialize <<<y
[[ $(<"$store/.gpg-id") == "$fingerprint_fixture" ]]
if initialize <<<y; then exit 1; fi

store="$PWD/existing-key"
export PASSWORD_STORE_DIR="$store"
mkdir "$store"
keys="sec:u::::::::::scESC:::+:
fpr:::::::::$fingerprint_fixture:"
if keys="$keys"$'\n'"$keys" initialize <<<y; then exit 1; fi
[[ ! -e "$store/.gpg-id" ]]
initialize <<<y
[[ $(<"$store/.gpg-id") == "$fingerprint_fixture" && $(<calls) == generated ]]
echo 'First-use setup, cancellation, store preservation and key selection passed'
