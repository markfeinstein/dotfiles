{
  config,
  lib,
  pkgs,
  ...
}:
let
  pi = config.programs.pi-coding-agent;
in
{
  config = {
    home.packages = [
      pkgs.pi-acp
      pkgs.antigravity-cli
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
      pkgs.chatgpt
    ];

    home.file."${pi.configDir}/AGENTS.md".source = ./AGENTS.md;
    home.file."dev/dotfiles/.pi/mcp.json".text = builtins.toJSON {
      mcpServers.superlogical.url = "https://www.superlogical.com/rex/community-mcp";
    };
    home.shellAliases.p = "pi";
    programs = {
      pi-coding-agent = {
        enable = true;

        keybindings = {
          "app.thinking.toggle" = [ ];
          "app.tools.expand" = [ ];
          "app.tree.filter.cycleForward" = [ ];
          "tui.editor.deleteToLineStart" = [ ];
        };

        settings = {
          acp.agents.agy = {
            preset = "agy";
            command = "agy";
            args = [
              "acp"
              "--stdio"
            ];
            toolMode = "pi-only";
            permissionPolicy = "prompt";
          };

          compaction = {
            reserveTokens = 40000;
            keepRecentTokens = 40000;
          };

          defaultProjectTrust = "always";
          defaultTools = [
            "+grep"
            "+find"
            "+ls"
            "+codemode"
            "+tool_search"
          ];
          hideThinkingBlock = true;
          quietStartup = true;

          packages = [
            "npm:pi-ask-user@latest"
            "${pkgs.pie-extensions}"
            "npm:@clementprevot/pi-session-search@latest"
            "npm:pi-intercom@latest"
            "npm:pi-web-access@latest"
          ];

          todo.display = "status-bar";
          displayTools.shortcut = "ctrl+o";

          statusBar = {
            context.progress.label = "used";
            customItems = [
              {
                id = "todos";
                statusKey = "todo";
                position = "right";
              }
            ];
            pillColorOverrides."custom:todos" = "terminal:bright-black";
          };
        };

        extraPackages = with pkgs; [
          antigravity-cli
          ffmpeg
          nodejs
          yt-dlp
        ];
      };
    };
  };
}
