{ lib, pkgs, ... }: {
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

    rex.passwordPicker.enable = true;
    rebuild.githubTokenReference = "op://Homelab/GitHub Personal Access Token/credential";

    neovim.features.ai = true;

    pi = {
      solidcraft.enable = pkgs.stdenv.hostPlatform.isDarwin;

      hiddenModels = {
        providers = [
          "anthropic"
          "claude-bridge"
          "claude-code"
        ];
        # Extend the shared default with Claude IDs from other providers (e.g. Copilot).
        ids = lib.mkOptionDefault [ "*claude-*" ];
      };

      skills = lib.mkAfter [
        "agent-memory"
        "obsidian"
      ];
      mcpPermissions.trustedServers = {
        solidcraft_app = {
          exactCommand = "/Applications/SolidCraft.app/Contents/MacOS/solidcraft-cli";
          exactArgs = [
            "mcp"
            "--connect"
            { loopbackPort = true; }
          ];
          allowAll = true;
        };
      };
    };
  };
}
