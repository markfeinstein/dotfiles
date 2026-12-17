#!/usr/bin/env bash
# Usage: bash rebuild-source.sh REBUILD_SCRIPT (the inlined script, run with
# this shell so the stub below is found before the wrapper's pinned nix)
# Runs `rebuild doctor` against a stub `nix` and checks which flake source it
# selects. Nothing is built, fetched, or activated.
set -euo pipefail

rebuild=$1
generated_rebuild=${2:-}
root=$(cd "$(mktemp -d)" && pwd -P)
export HOME="$root/home"
mkdir -p "$HOME" "$root/bin"

# Use this shell for the stub and rebuild; a sandbox may lack bash on PATH.
printf '#!%s\n' "$BASH" >"$root/bin/nix"
cat >>"$root/bin/nix" <<'STUB'
case "$*" in
  --version) echo 'nix (stub)' ;;
  *--apply*) printf 'testhost\nwork\n' ;;
  *profile.name*) echo work ;;
  *primaryUser* | *home.username*) id -un ;;
  *homeDirectory* | *.home) echo "$HOME" ;;
  *) echo stub ;;
esac
STUB
chmod +x "$root/bin/nix"
export PATH="$root/bin:$PATH"

make_repo() {
  mkdir -p "$1"
  git -C "$1" init -q
  touch "$1/flake.nix"
}
make_repo "$root/work-checkout"
make_repo "$root/other-checkout"

sources="$root/sources"
mkdir -p "$sources"
unset DOTFILES_FLAKE DOTFILES_PERSONAL_FLAKE DOTFILES_WORK_FLAKE DOTFILES_REPO
export DOTFILES_PROFILE=work DOTFILES_HOST=testhost DOTFILES_SOURCE_DIR="$sources"

expect() {
  local label=$1 expected=$2 output actual
  shift 2
  output=$(cd "$root" && env "$@" "$BASH" "$rebuild" doctor 2>&1) || {
    printf 'FAIL %s: rebuild exited non-zero\n%s\n' "$label" "$output" >&2
    exit 1
  }
  actual=$(sed -n 's/^Source: //p; s/^Mode: \([a-z]*\) .*/\1/p' <<<"$output" | paste -sd ' ' -)
  [[ "$actual" == "$expected" ]] || {
    printf 'FAIL %s: expected "%s", got "%s"\n%s\n' "$label" "$expected" "$actual" "$output" >&2
    exit 1
  }
  printf 'ok %s\n' "$label"
}

test_generated_github_reference() {
  local assignment actual expected='op://Homelab/GitHub Personal Access Token/credential'
  [[ -x "$generated_rebuild" ]] || {
    printf 'FAIL generated GitHub reference: missing rebuild executable\n' >&2
    exit 1
  }
  assignment=$(awk '
    /^if \[\[ -z "\$\{DOTFILES_NIX_GITHUB_TOKEN_REFERENCE\+x\}" \]\]; then$/,/^fi$/
  ' "$generated_rebuild")
  [[ -n "$assignment" ]] || {
    printf 'FAIL generated GitHub reference: default assignment not found\n' >&2
    exit 1
  }
  actual=$(env -u DOTFILES_NIX_GITHUB_TOKEN_REFERENCE "$BASH" -c \
    "$assignment"$'\n''printf "%s" "$DOTFILES_NIX_GITHUB_TOKEN_REFERENCE"')
  [[ "$actual" == "$expected" ]] || {
    printf 'FAIL generated GitHub reference: expected <%s>, got <%s>\n' "$expected" "$actual" >&2
    exit 1
  }
  actual=$(DOTFILES_NIX_GITHUB_TOKEN_REFERENCE='' "$BASH" -c \
    "$assignment"$'\n''printf "%s" "$DOTFILES_NIX_GITHUB_TOKEN_REFERENCE"')
  [[ -z "$actual" ]] || {
    printf 'FAIL generated GitHub reference: explicit empty override was replaced\n' >&2
    exit 1
  }
  printf 'ok generated GitHub reference preserves quoting and overrides\n'
}

test_lockfile_commit_subject() {
  local repo="$root/lockfile-only" marker="$root/pi-called" subject
  mkdir -p "$repo" "$root/commit-tmp"
  git -C "$repo" init -q
  git -C "$repo" config user.name Test
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config commit.gpgsign false
  printf '{}\n' >"$repo/flake.lock"
  git -C "$repo" add flake.lock

  (
    cd "$repo"
    eval "$(awk '/^(commit_index|release_bump_only)\(\) \{/,/^\}/' "$rebuild")"
    manual_message=''
    commit_model=''
    tmp_dir="$root/commit-tmp"
    fallback_message=0
    committed=no
    fail() { printf 'FAIL lockfile-only commit: %s\n' "$*" >&2; exit 1; }
    confirm() { touch "$marker"; return 1; }
    pi() { touch "$marker"; return 1; }
    commit_index
  )

  subject=$(git -C "$repo" log -1 --format=%s)
  [[ "$subject" == 'chore(flake): update inputs' ]] || {
    printf 'FAIL lockfile-only commit: unexpected subject "%s"\n' "$subject" >&2
    exit 1
  }
  [[ ! -e "$marker" ]] || {
    printf 'FAIL lockfile-only commit: prompted or called Pi\n' >&2
    exit 1
  }
  printf 'ok lockfile-only commit skips Pi\n'
}

# A flake.nix change that only moves a `# rebuild: latest-release` url is an
# input update; any other flake.nix change still needs a reviewed subject.
test_release_bump_commit_subject() {
  local repo="$root/release-bump" marker="$root/release-pi-called" subject
  mkdir -p "$repo" "$root/release-tmp"
  git -C "$repo" init -q
  git -C "$repo" config user.name Test
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config commit.gpgsign false
  printf '{\n  inputs.tool = {\n    url = "github:acme/tool/v1.0.0"; # rebuild: latest-release\n  };\n}\n' >"$repo/flake.nix"
  printf '{}\n' >"$repo/flake.lock"
  git -C "$repo" add flake.nix flake.lock
  git -C "$repo" commit -qm init

  run_commit() (
    cd "$repo"
    eval "$(awk '/^(commit_index|release_bump_only)\(\) \{/,/^\}/' "$rebuild")"
    manual_message=''
    commit_model=''
    tmp_dir="$root/release-tmp"
    fallback_message=0
    committed=no
    fail() { printf 'stopped: %s\n' "$*" >&2; exit 1; }
    confirm() { touch "$marker"; return 1; }
    pi() { touch "$marker"; return 1; }
    commit_index
  )

  sed -i.bak 's#v1.0.0#v1.1.0#' "$repo/flake.nix" && rm -f "$repo/flake.nix.bak"
  printf '{"v":2}\n' >"$repo/flake.lock"
  git -C "$repo" add flake.nix flake.lock
  run_commit
  subject=$(git -C "$repo" log -1 --format=%s)
  [[ "$subject" == 'chore(flake): update inputs' && ! -e "$marker" ]] || {
    printf 'FAIL release bump commit: subject "%s" or Pi was called\n' "$subject" >&2
    exit 1
  }

  printf '# note\n' >>"$repo/flake.nix"
  git -C "$repo" add flake.nix
  if run_commit 2>/dev/null || [[ ! -e "$marker" ]]; then
    printf 'FAIL release bump commit: other flake.nix edits skipped review\n' >&2
    exit 1
  fi
  printf 'ok release-tag bump commit skips Pi; other flake.nix edits do not\n'
}

# After the initial review, a final review that differs from the approved tree
# only in flake.lock and release-tag url lines does not ask again; any other
# change since approval still does.
test_final_review_skips_input_updates() {
  local repo="$root/final-review" marker="$root/final-review-confirmed" approved
  mkdir -p "$repo"
  git -C "$repo" init -q
  git -C "$repo" config user.name Test
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config commit.gpgsign false
  printf '{\n  inputs.tool = {\n    url = "github:acme/tool/v1.0.0"; # rebuild: latest-release\n  };\n}\n' >"$repo/flake.nix"
  printf '{}\n' >"$repo/flake.lock"
  printf 'one\n' >"$repo/notes.txt"
  git -C "$repo" add flake.nix flake.lock notes.txt
  git -C "$repo" commit -qm init

  review() (
    cd "$repo"
    eval "$(awk '/^(review_index|release_bump_only)\(\) \{/,/^\}/' "$rebuild")"
    log() { :; }
    fail() { printf 'stopped: %s\n' "$*" >&2; exit 1; }
    confirm() { touch "$marker"; return 0; }
    review_index "$@" >/dev/null
  )

  printf 'two\n' >"$repo/notes.txt"
  git -C "$repo" add notes.txt
  review 'Initial review'
  [[ -e "$marker" ]] || {
    printf 'FAIL final review: initial review did not ask\n' >&2
    exit 1
  }
  rm "$marker"
  approved=$(git -C "$repo" write-tree)

  sed -i.bak 's#v1.0.0#v1.1.0#' "$repo/flake.nix" && rm -f "$repo/flake.nix.bak"
  printf '{"v":2}\n' >"$repo/flake.lock"
  git -C "$repo" add flake.nix flake.lock
  review 'Final pre-commit review' "$approved"
  [[ ! -e "$marker" ]] || {
    printf 'FAIL final review: asked again for input updates only\n' >&2
    exit 1
  }

  printf 'three\n' >"$repo/notes.txt"
  git -C "$repo" add notes.txt
  review 'Final pre-commit review' "$approved"
  [[ -e "$marker" ]] || {
    printf 'FAIL final review: a source change after approval skipped review\n' >&2
    exit 1
  }
  rm "$marker"

  printf 'two\n' >"$repo/notes.txt"
  printf '# note\n' >>"$repo/flake.nix"
  git -C "$repo" add notes.txt flake.nix
  review 'Final pre-commit review' "$approved"
  [[ -e "$marker" ]] || {
    printf 'FAIL final review: another flake.nix edit after approval skipped review\n' >&2
    exit 1
  }
  printf 'ok final review skips input-only updates; other changes still ask\n'
}

test_github_login_sync() (
  local marker="$root/gh-sync" profile=personal
  local nix_github_token_entry=github/nix-api-token nix_github_token_reference=unused
  export PASSWORD_STORE_DIR="$root/gh-store" NIX_CONFIG='warn-dirty = false'
  export GH_TOKEN=EXAMPLE_CI GITHUB_TOKEN=EXAMPLE_CI
  mkdir -p "$PASSWORD_STORE_DIR/github"
  echo EXAMPLE_RECIPIENT >"$PASSWORD_STORE_DIR/.gpg-id"
  touch "$PASSWORD_STORE_DIR/$nix_github_token_entry.gpg"
  eval "$(awk '/^run_flake_update\(\) \{/,/^\}/' "$generated_rebuild")"
  fail() { echo "FAIL gh sync: $*" >&2; exit 1; }
  gh() {
    echo gh >>"$marker"
    [[ "$*" == 'auth token --hostname github.com' && -z ${GH_TOKEN+x}${GITHUB_TOKEN+x} ]] || return 1
    printf 'EXAMPLE_LOGIN\n'
  }
  pass() {
    local value
    echo "$*" >>"$marker"
    [[ "$*" == 'insert --multiline --force github/nix-api-token' ]] || return 1
    read -r value
    [[ "$value" == EXAMPLE_LOGIN ]] || return 1
    [[ ${save_status:-0} == 0 ]] || return 1
    printf 'encrypted\n' >"$PASSWORD_STORE_DIR/$nix_github_token_entry.gpg"
  }
  nix() {
    echo "$*" >>"$marker"
    [[ "$NIX_CONFIG" == $'warn-dirty = false\nextra-access-tokens = github.com=EXAMPLE_LOGIN' ]]
  }
  run_flake_update nixpkgs >"$marker.log" 2>&1
  [[ ! -s "$marker.log" && "$NIX_CONFIG" == 'warn-dirty = false' ]]
  [[ $(<"$marker") == $'gh\ninsert --multiline --force github/nix-api-token\nflake update nixpkgs' ]]

  save_status=1 run_flake_update >"$marker.log" 2>&1
  grep -q 'could not save' "$marker.log"
  PASSWORD_STORE_DIR="$root/uninitialized" run_flake_update >"$marker.log" 2>&1
  grep -q 'not initialized' "$marker.log"
  [[ $(grep -c '^insert ' "$marker") == 2 ]]
  dotfiles-init-pass() { echo EXAMPLE_RECIPIENT >"$PASSWORD_STORE_DIR/.gpg-id"; }
  mkdir -p "$root/fresh/github"
  PASSWORD_STORE_DIR="$root/fresh" run_flake_update >"$marker.log" 2>&1
  [[ ! -s "$marker.log" && -s "$root/fresh/$nix_github_token_entry.gpg" ]]
  printf 'ok personal update encrypts the saved gh login and uses it directly even without a writable store\n'
)

test_github_token_injection() {
  local store="$root/password-store" marker="$root/github-token" args config
  mkdir -p "$store/github"
  touch "$store/github/nix-api-token.gpg"

  (
    eval "$(awk '/^run_flake_update\(\) \{/,/^\}/' "$rebuild")"
    export PASSWORD_STORE_DIR="$store"
    export NIX_CONFIG='warn-dirty = false'
    nix_github_token_entry=github/nix-api-token
    nix_github_token_reference=''
    profile=work
    gh() { touch "$marker.gh-called"; return 1; }
    fail() { printf 'FAIL GitHub token injection: %s\n' "$*" >&2; exit 1; }
    pass() {
      [[ "$*" == 'show github/nix-api-token' ]] || exit 1
      printf 'EXAMPLE_TOKEN\nmetadata that must not be passed to Nix\n'
    }
    nix() {
      printf '%s\n' "$*" >"$marker.args"
      printf '%s\n' "${NIX_CONFIG:-}" >"$marker.config"
    }
    run_flake_update nixpkgs
    [[ ! -e "$marker.gh-called" ]]
    profile=personal
    gh() { printf 'EXAMPLE_PARTIAL\n'; return 1; }
    run_flake_update nixpkgs
  )

  args=$(<"$marker.args")
  config=$(<"$marker.config")
  [[ "$args" == 'flake update nixpkgs' && "$args" != *EXAMPLE_TOKEN* ]] || {
    printf 'FAIL GitHub token injection: token reached command arguments\n' >&2
    exit 1
  }
  [[ "$config" == *'warn-dirty = false'* \
    && "$config" == *'extra-access-tokens = github.com=EXAMPLE_TOKEN'* \
    && "$config" != *'metadata that must not be passed to Nix'* ]] || {
    printf 'FAIL GitHub token injection: unexpected NIX_CONFIG\n' >&2
    exit 1
  }
  printf 'ok GitHub token is scoped to Nix configuration\n'
}

test_onepassword_github_token_fallback() {
  local store="$root/onepassword-store" marker="$root/github-onepassword" args config
  mkdir -p "$store"

  (
    eval "$(awk '/^run_flake_update\(\) \{/,/^\}/' "$rebuild")"
    export PASSWORD_STORE_DIR="$store"
    export NIX_CONFIG='warn-dirty = false'
    nix_github_token_entry=github/nix-api-token
    profile=personal
    gh() { printf 'invalid\noutput\n'; }
    nix_github_token_reference='op://Private/Nix GitHub API token/password'
    fail() { printf 'FAIL 1Password GitHub token: %s\n' "$*" >&2; exit 1; }
    op() {
      printf '%s\n' "$*" >"$marker.op-args"
      printf '%s\n' "${OP_BIOMETRIC_UNLOCK_ENABLED:-}" >"$marker.op-biometric"
      printf 'EXAMPLE_OP_TOKEN\n'
    }
    nix() {
      printf '%s\n' "$*" >"$marker.args"
      printf '%s\n' "${NIX_CONFIG:-}" >"$marker.config"
    }
    run_flake_update
  )

  args=$(<"$marker.args")
  config=$(<"$marker.config")
  [[ "$(<"$marker.op-args")" == 'read op://Private/Nix GitHub API token/password' \
    && "$(<"$marker.op-biometric")" == true \
    && "$args" == 'flake update' \
    && "$args" != *EXAMPLE_OP_TOKEN* \
    && "$config" == *'extra-access-tokens = github.com=EXAMPLE_OP_TOKEN'* ]] || {
    printf 'FAIL 1Password GitHub token: unexpected credential flow\n' >&2
    exit 1
  }
  printf 'ok 1Password GitHub token is scoped to Nix configuration\n'
}

test_missing_github_token_falls_back() {
  local store="$root/empty-password-store" marker="$root/github-fallback"
  mkdir -p "$store"

  (
    eval "$(awk '/^run_flake_update\(\) \{/,/^\}/' "$rebuild")"
    export PASSWORD_STORE_DIR="$store"
    export NIX_CONFIG='warn-dirty = false'
    profile=personal
    gh() { touch "$marker.gh-called"; return 1; }
    nix_github_token_entry=github/custom
    nix_github_token_reference=''
    fail() { printf 'FAIL GitHub token fallback: %s\n' "$*" >&2; exit 1; }
    pass() { touch "$marker.pass-called"; exit 1; }
    nix() {
      printf '%s\n' "$*" >"$marker.args"
      printf '%s\n' "${NIX_CONFIG:-}" >"$marker.config"
    }
    run_flake_update
  )

  [[ ! -e "$marker.pass-called" && ! -e "$marker.gh-called" \
    && "$(<"$marker.args")" == 'flake update' \
    && "$(<"$marker.config")" == 'warn-dirty = false' ]] || {
    printf 'FAIL GitHub token fallback: missing entry changed update behavior\n' >&2
    exit 1
  }
  printf 'ok missing GitHub token keeps unauthenticated update behavior\n'
}

test_single_final_secret_scan() {
  local scan_count update_line scan_line build_line
  scan_count=$(grep -c '^scan_index$' "$rebuild")
  update_line=$(grep -n '^update_lock$' "$rebuild" | cut -d: -f1)
  scan_line=$(grep -n '^scan_index$' "$rebuild" | cut -d: -f1)
  build_line=$(grep -n '^build_configuration$' "$rebuild" | cut -d: -f1)

  [[ "$scan_count" == 1 && "$update_line" -lt "$scan_line" && "$scan_line" -lt "$build_line" ]] || {
    printf 'FAIL secret scan ordering: expected one scan after update and before build\n' >&2
    exit 1
  }
  printf 'ok staged secrets are scanned once after generated changes\n'
}

test_build_falls_back_when_substitute_fails() {
  local built_path="$root/build-output" args_file="$root/build-args"
  mkdir -p "$built_path"
  : >"$built_path/activate"
  chmod +x "$built_path/activate"
  (
    eval "$(awk '/^build_configuration\(\) \{/,/^\}/' "$rebuild")"
    log() { :; }
    fail() { printf 'FAIL build fallback: %s\n' "$*" >&2; exit 1; }
    nix() { printf '%s\n' "$*" >"$args_file"; printf '%s\n' "$built_path"; }
    source_mode=local
    os=linux
    config=personal
    target=example#activationPackage
    built_output=''
    nix_args=()
    build_configuration
    [[ "$(<"$args_file")" == *'--fallback'* ]] || {
      printf 'FAIL build fallback: nix build did not request --fallback\n' >&2
      exit 1
    }
  )
  printf 'ok rebuild falls back to a source build when a substitute fails\n'
}

test_local_yabai() (
  eval "$(awk '/^build_configuration\(\) \{/,/^\}/' "$rebuild")"
  log() { :; }
  fail() { printf 'FAIL local yabai: %s\n' "$*" >&2; exit 1; }
  local source_mode=local os=darwin config=personal source_ref=$root/work-checkout
  local attr=darwinConfigurations.personal target=example#system built_output='' fixture_channel=local
  local checkout=$HOME/dev/yabai/main output_dir=$root/darwin args_file=$root/darwin-args
  local -a nix_args=()
  mkdir -p "$output_dir/sw/bin"
  touch "$output_dir/activate" "$output_dir/sw/bin/darwin-rebuild"
  chmod +x "$output_dir/activate" "$output_dir/sw/bin/darwin-rebuild"
  nix() {
    if [[ $1 == eval ]]; then
      [[ $* == *"$source_ref#$attr.config"* && $* == *dotfiles.yabai.installSource* ]] || return 1
      printf '%s' "$fixture_channel"
    else
      printf '%s\n' "$*" >"$args_file"
      printf '%s\n' "$output_dir"
    fi
  }

  check_signed_channels() {
    local fixture_channel
    for fixture_channel in nightly release; do
      build_configuration
      if grep -q -- '--override-input' "$args_file"; then fail "$fixture_channel was overridden"; fi
    done
  }

  if (build_configuration) 2>"$root/yabai-error"; then fail 'missing checkout accepted'; fi
  grep -Fq 'local yabai checkout missing' "$root/yabai-error"
  check_signed_channels

  mkdir -p "$checkout"
  git -C "$checkout" init -qb main
  touch "$checkout/flake.nix"
  git -C "$checkout" add flake.nix
  git -C "$checkout" -c user.name=Test -c user.email=test@example.com commit -qm init
  local rev
  rev=$(git -C "$checkout" rev-parse HEAD)
  build_configuration
  grep -Fq -- "--override-input yabai git+file://$checkout?ref=main&rev=$rev" "$args_file"
  grep -Fq -- '--no-write-lock-file' "$args_file"
  check_signed_channels
  printf 'ok only explicit local yabai builds require a checkout\n'
)

test_generated_github_reference
test_lockfile_commit_subject
test_release_bump_commit_subject
test_final_review_skips_input_updates
test_github_login_sync
test_github_token_injection
test_onepassword_github_token_fallback
test_missing_github_token_falls_back
test_single_final_secret_scan
test_build_falls_back_when_substitute_fails
test_local_yabai

expect 'no persisted source uses the default' 'github:markfeinstein/dotfiles/main remote'

printf '%s/\n' "$root/work-checkout" >"$sources/work"
expect 'persisted checkout beats the default' "$root/work-checkout local"
expect 'profile variable beats a persisted checkout' 'github:example/env remote' \
  DOTFILES_WORK_FLAKE=github:example/env
expect 'DOTFILES_REPO beats a persisted checkout' "$root/other-checkout local" \
  DOTFILES_REPO="$root/other-checkout"

printf 'github:example/persisted\n' >"$sources/work"
expect 'persisted remote flake beats the default' 'github:example/persisted remote'
