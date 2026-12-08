{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.file.".pi/agent/extensions/work-haiku-compaction" = lib.mkIf config.dotfiles.pi.enable {
    source = import ../modules/home/pi/sol-compaction.nix {
      inherit pkgs;
      profile = "work";
    };
  };

  profile = {
    name = "work";
    obsidian.vaults = lib.mkDefault [
      {
        name = "work";
        path = "~/vaults/work";
      }
    ];
  };

  dotfiles = {
    neovim.features.ai = true;

    pi.skills = lib.mkAfter [
      "agent-memory"
      "obsidian"
    ];
  };
}
