{
  config,
  lib,
  ...
}:
{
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

    # Work sessions compact with Claude or Gemini, not OpenAI. Haiku writes
    # the summary through the Claude bridge, and Gemini on Vertex takes requests
    # too large for Haiku. Without the bridge, Gemini writes every summary.
    pi.groundedCompaction = {
      enable = true;
      config = lib.mkDefault (
        let
          gemini = {
            model = "google-vertex/gemini-4-neon";
            thinkingLevel = "medium";
          };
        in
        if config.dotfiles.pi.claudeBridge.enable then
          {
            defaultPreset = "haiku";
            largeContextPreset = "gemini";
            presets = {
              haiku = {
                model = "claude-bridge/claude-haiku-5-5";
                thinkingLevel = "low";
              };
              inherit gemini;
            };
          }
        else
          {
            defaultPreset = "gemini";
            presets = { inherit gemini; };
          }
      );
    };
  };
}
