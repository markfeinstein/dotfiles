{
  lib,
  pkgs,
  ...
}:
{
  profile = {
    name = "personal";
    obsidian.vaults = lib.mkDefault [
      {
        name = "personal";
        path = "~/vaults/personal";
      }
    ];
  };

  dotfiles = {
    credentials.enable = true;
    homelab.enable = true;

    openlogi = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      enable = lib.mkDefault true;
      deviceId = lib.mkDefault "unit:435a1a87";
    };

    rebuild.githubTokenReference = "op://Homelab/GitHub Personal Access Token/credential";

    neovim.features.ai = true;
  };
}
