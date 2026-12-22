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
  includeLine = lib.optionalString (includes != [ ]) (
    "Include ${lib.concatMapStringsSep " " quote includes}"
  );
  fallback = pkgs.writeText "ssh-hosts-fallback.conf" (includeLine + "\n");
  enrolled = pkgs.writeText "ssh-hosts-github.conf" ''
    Host github.com
      User git
      IdentityAgent none
      ForwardAgent no
      IdentitiesOnly yes
      IdentityFile ~/.ssh/id_ed25519_github
      UseKeychain yes

    ${lib.optionalString (includes != [ ]) ''
      Host * !github.com
        ${includeLine}
    ''}
  '';
  path = "${config.xdg.stateHome}/dotfiles/ssh-hosts.conf";
in
{
  inherit includes path;
  include = quote path;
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
