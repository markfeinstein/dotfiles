# The Nix wrapper supplies the configured store and identity.
# shellcheck shell=bash disable=SC2154
umask 077
shopt -s nullglob dotglob

check_empty_store() {
  local files=("$store"/*)
  if [[ ! -d "$store" || -L "$store" || ! -O "$store" || ! -r "$store" || ! -x "$store" ||
        ! "${PASSWORD_STORE_DIR:-$store}" -ef "$store" || -n ${PASSWORD_STORE_KEY:-} ||
        ${#files[@]} != 0 ]]; then
    echo 'Automatic pass setup needs an empty, user-owned profile store. Check your pass configuration.' >&2
    exit 1
  fi
}
check_empty_store

# Consider only a single usable primary key with encryption capability.
keys=$(gpg --batch --with-colons --list-secret-keys)
if [[ "$keys" == *sec:* ]]; then
  fingerprint=$(awk -F: '
    $1 == "sec" { count++; primary = ($2 !~ /^[redi]$/ && $12 ~ /E/ && $15 == "+") }
    $1 == "fpr" && primary { id = $10; primary = 0 }
    END { if (count == 1) print id }
  ' <<<"$keys")
  if [[ -z "$fingerprint" ]]; then
    echo 'No unambiguous local encryption key. Choose a recipient with pass init <fingerprint>.' >&2
    exit 1
  fi
  printf 'Initialize %s with existing GPG key %s? [y/N] ' "$store" "$fingerprint" >&2
else
  fingerprint=''
  printf 'Create a GPG key for %s and initialize %s? [y/N] ' "$identity" "$store" >&2
fi
read -r answer
[[ "$answer" == [yY] || "$answer" == [yY][eE][sS] ]] || exit 1
if [[ -z "$fingerprint" ]]; then
  # Leave passphrase entry to pinentry. B denotes a primary key plus subkey.
  fingerprint=$(gpg --yes --status-fd 1 --quick-generate-key "$identity" default default 2y |
    awk '$1 == "[GNUPG:]" && $2 == "KEY_CREATED" && $3 == "B" { print $4 }')
  echo 'Back up the new GPG private key and revocation certificate securely.' >&2
fi
[[ "$fingerprint" =~ ^[[:xdigit:]]{40}$ ]] || exit 1

# pass init would re-encrypt existing entries, so recheck after the prompts.
check_empty_store
export PASSWORD_STORE_DIR="$store"
pass init "$fingerprint"
[[ -s "$store/.gpg-id" ]]
