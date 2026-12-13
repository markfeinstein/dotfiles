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

    rex.passwordPicker.enable = true;
    rebuild.githubTokenReference = "op://Homelab/GitHub Personal Access Token/credential";

    neovim.features.ai = true;

    pi = {
      solidcraft.enable = pkgs.stdenv.hostPlatform.isDarwin;

      # Personal sessions compact with OpenAI only. Luna writes the summary;
      # requests too large for Luna's window go to Sol.
      groundedCompaction = {
        enable = true;
        config = lib.mkDefault {
          defaultPreset = "luna";
          largeContextPreset = "sol";
          presets = {
            luna = {
              model = "openai-codex/gpt-6-luna";
              thinkingLevel = "low";
            };
            sol = {
              model = "openai-codex/gpt-6.2-sol";
              thinkingLevel = "medium";
            };
          };
        };
      };

      hiddenModels = {
        providers = [
          "anthropic"
          "claude-bridge"
          "claude-code"
        ];
        # Extend the shared default with Claude IDs from other providers (e.g. Copilot).
        ids = lib.mkOptionDefault [ "*claude-*" ];
        # Removed from the upstream Codex picker for most users.
        idsByProvider.openai-codex = [
          "gpt-5.6-sol"
          "gpt-5.6-terra"
        ];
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
