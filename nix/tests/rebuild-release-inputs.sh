#!/usr/bin/env bash
# Usage: bash rebuild-release-inputs.sh REBUILD_SCRIPT
# Exercises rebuild's release-tag input bump against a stub `git` that lists
# tags; nothing is fetched.
set -euo pipefail

rebuild=$1
root=$(cd "$(mktemp -d)" && pwd -P)
mkdir -p "$root/bin" "$root/repo"

printf '#!%s\n' "$BASH" >"$root/bin/git"
cat >>"$root/bin/git" <<'STUB'
[[ "$1 $2 $3" == "ls-remote --tags --refs" ]] || exit 2
[[ "$4" == https://github.com/acme/tool.git ]] || exit 2
for tag in v0.9.2 v0.10.0 v0.89.2 v0.90.0 v0.91.0-rc.1 v1.0 nightly; do
  printf '%040d\trefs/tags/%s\n' 0 "$tag"
done
STUB
chmod +x "$root/bin/git"
export PATH="$root/bin:$PATH"

functions=$(sed -n '/^release_inputs()/,/^}/p; /^latest_release_tag()/,/^}/p; /^bump_release_inputs()/,/^}/p' "$rebuild")
[[ -n "$functions" ]] || { echo 'release input functions not found' >&2; exit 1; }
log() { :; }
eval "$functions"
cd "$root/repo"

write_flake() {
  cat >flake.nix <<NIX
{
  inputs = {
    tool = {
      url = "github:acme/tool/$1"; # rebuild: latest-release
      flake = false;
    };
    pinned = {
      url = "github:acme/tool/v0.1.0";
      flake = false;
    };
  };
}
NIX
}

write_flake v0.89.2
[[ "$(release_inputs)" == $'tool\tacme\ttool\tv0.89.2' ]]
[[ "$(latest_release_tag acme tool)" == v0.90.0 ]]

input_updates=()
bump_release_inputs
grep -qF '"github:acme/tool/v0.90.0"; # rebuild: latest-release' flake.nix
grep -qF '"github:acme/tool/v0.1.0";' flake.nix

write_flake v0.89.2
input_updates=(other)
bump_release_inputs
grep -qF '"github:acme/tool/v0.89.2"' flake.nix

input_updates=(tool)
bump_release_inputs
grep -qF '"github:acme/tool/v0.90.0"' flake.nix

echo 'rebuild release inputs: ok'
