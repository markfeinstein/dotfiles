{
  config,
  lib,
  pkgs,
}:
pkgs.writeShellApplication {
  name = "dotfiles-init-pass";
  runtimeInputs = [
    pkgs.gnupg
    pkgs.gawk
    pkgs.pass
  ];
  text = ''
    [[ -t 0 && -t 2 && $EUID != 0 ]] || exit 1
    store=${lib.escapeShellArg config.dotfiles.credentials.passwordStoreDirectory}
    identity=${lib.escapeShellArg "${config.profile.user.fullName} (Password Store)"}
  ''
  + builtins.readFile ./init-pass.sh;
}
