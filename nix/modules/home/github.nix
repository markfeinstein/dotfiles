{ config, lib, ... }:
let
  personal = config.profile.name == "personal";
in
{
  # gh-dash.nix adds the gh-dash extension. Home Manager configures gh as the
  # Git credential helper for HTTPS GitHub remotes without an activation login.
  programs.gh = {
    enable = true;
    settings.git_protocol = if personal then "https" else "ssh";
  };

  programs.git.settings.url."https://github.com/".insteadOf = lib.mkIf personal [
    "git@github.com:"
    "ssh://git@github.com/"
  ];
}
