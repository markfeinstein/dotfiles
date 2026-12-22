{
  config,
  lib,
  pkgs,
}:
let
  includes =
    config.dotfiles.ssh.localIncludes
    ++ lib.optional config.dotfiles.ssh.onePasswordAgent.enable "~/.ssh/1Password/config";
  quote = value: ''"${lib.replaceStrings [ "\\" "\"" ] [ "\\\\" "\\\"" ] value}"'';
  indent = lib.concatMapStrings (line: "  ${line}\n");
  configName = "dotfiles-personal-ssh-config";
  render =
    enrolled:
    pkgs.writeText configName (
      ''
        IgnoreUnknown UseKeychain

        Host github.com
          User git
      ''
      + lib.optionalString enrolled (indent [
        "IdentityAgent none"
        "ForwardAgent no"
        "IdentitiesOnly yes"
        "IdentityFile ~/.ssh/id_ed25519_github"
        "UseKeychain yes"
      ])
      + lib.optionalString (includes != [ ]) (
        "\nHost *${lib.optionalString enrolled " !github.com"}\n"
        + indent (map (path: "Include ${quote path}") includes)
      )
      + "\n"
      + config.home.file.".ssh/config".text
    );
in
{
  inherit includes;
  path = "${config.xdg.stateHome}/dotfiles/ssh-config";
  install = pkgs.writeShellScript "install-github-ssh-config" ''
    set -eu
    dest=$1
    key=$HOME/.ssh/id_ed25519_github
    store=${lib.escapeShellArg builtins.storeDir}
    check_destination() {
      replace=()
      if [[ -L $dest ]]; then
        local target
        IFS= read -r -d "" target < <(${pkgs.coreutils}/bin/readlink -z -- "$dest") || return 1
        if [[ $target =~ ^"$store"/[a-z0-9]{32}-${configName}$ ]]; then
          replace=(-f)
          return 0
        fi
      elif [[ ! -e $dest ]]; then
        return 0
      fi
      printf 'SSH config: refusing to replace unowned path %s\n' "$dest" >&2
      return 1
    }
    if [[ $# == 2 && ! -e $key && ! -L $key ]]; then
      check_destination
      "$2" || echo "GitHub SSH enrollment incomplete; check ~/.ssh before retrying." >&2
    fi
    selected=${render false}
    if [[ -f $key && -s $key && ! -L $key ]]; then
      selected=${render true}
    fi
    ${pkgs.coreutils}/bin/mkdir -p -- "''${dest%/*}"
    # Recheck after any interactive prompt. An absent target needs no force.
    check_destination
    exec ${pkgs.coreutils}/bin/ln -snT "''${replace[@]}" -- "$selected" "$dest"
  '';
}
