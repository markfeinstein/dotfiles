{
  lib,
  personal,
  pkgs,
  work,
}:
assert personal.programs.gh.settings.git_protocol == "https";
assert work.programs.gh.settings.git_protocol == "ssh";
assert !(personal.home.activation ? githubSSH);
let
  personalGit = personal.xdg.configFile."git/config".source;
  workGit = work.xdg.configFile."git/config".source;
  personalSsh = personal.home.file.".ssh/config".source;
in
pkgs.runCommand "personal-github-https-check" { nativeBuildInputs = [ pkgs.gitMinimal ]; } ''
  export HOME="$PWD/home" XDG_CONFIG_HOME="$PWD/xdg" GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$HOME" "$XDG_CONFIG_HOME"
  git init -q fixture
  cd fixture
  git remote add origin https://example.com/example/project.git

  check_url() {
    local actual
    git remote set-url origin "$1"
    for args in "" --push; do
      actual=$(git remote get-url $args origin)
      if [[ "$actual" != "$2" ]]; then
        printf 'FAIL: expected %s, got %s\n' "$2" "$actual" >&2
        return 1
      fi
    done
  }

  export GIT_CONFIG_GLOBAL=${personalGit}
  check_url git@github.com:example/project.git https://github.com/example/project.git
  check_url ssh://git@github.com/example/project.git https://github.com/example/project.git
  check_url https://github.com/example/project.git https://github.com/example/project.git
  check_url git@example.com:example/project.git git@example.com:example/project.git
  check_url ssh://git@github.com.example.com/example/project.git ssh://git@github.com.example.com/example/project.git
  git config --get-urlmatch credential.helper https://github.com/example/project.git | \
    grep -Fx ${lib.escapeShellArg "${lib.getExe personal.programs.gh.package} auth git-credential"}

  export GIT_CONFIG_GLOBAL=${workGit}
  check_url git@github.com:example/project.git git@github.com:example/project.git

  echo 'PASS: personal GitHub fetch and push URLs use HTTPS and gh; work and other hosts are unchanged'

  test -f ${personalSsh}
  test ! -L ${personalSsh}
  if grep -Fq id_ed25519_github ${personalSsh}; then
    echo 'FAIL: the generated SSH config still selects the enrolled GitHub key' >&2
    exit 1
  fi
  echo 'PASS: Home Manager generates SSH config without GitHub key enrollment'
  touch "$out"
''
