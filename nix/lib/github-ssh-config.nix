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
  includeLines = lib.concatMapStrings (path: "  Include ${quote path}\n") includes;
  fallback = pkgs.writeText "ssh-hosts-fallback.conf" includeLines;
  enrolled = pkgs.writeText "ssh-hosts-github.conf" ''
    Host github.com
      IdentityAgent none
      ForwardAgent no
      IdentitiesOnly yes
      IdentityFile ~/.ssh/id_ed25519_github
      UseKeychain yes

    ${lib.optionalString (includes != [ ]) ("Host * !github.com\n" + includeLines)}
  '';
in
{
  inherit includes;
  path = "${config.home.homeDirectory}/.ssh/dotfiles-hosts.conf";
  include = "~/.ssh/dotfiles-hosts.conf";
  install = pkgs.writeShellScript "install-github-ssh-config" ''
    set -eu
    key=$HOME/.ssh/id_ed25519_github
    fragment=${fallback}
    if [[ -f $key && -s $key && ! -L $key ]]; then
      fragment=${enrolled}
    fi
    exec ${pkgs.coreutils}/bin/install -D -m 0600 -- "$fragment" "$1"
  '';
}
