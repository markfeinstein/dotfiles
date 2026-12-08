{
  lib,
  pkgs,
}:
let
  powerlinePillColors = {
    token_in = "terminal:bright-blue";
    token_out = "terminal:bright-blue";
    context_pct = "terminal:bright-blue";
    cost = "terminal:bright-yellow";
    model = "terminal:bright-magenta";
    thinking = "terminal:bright-cyan";
    path = "terminal:bright-blue";
    git = "terminal:bright-cyan";
    gitClean = "terminal:bright-green";
    gitDirty = "terminal:bright-red";
    shell_mode = "terminal:bright-green";
    queue = "terminal:bright-yellow";
  };
in
{
  defaultProvider = "openai-codex";
  # Neovim's CodeCompanion chat uses the same OpenAI model
  # (nvim/plugin/codecompanion.lua).
  defaultModel = "gpt-6.2-sol";
  defaultThinkingLevel = "high";
  externalEditor = "nvim";
  hideThinkingBlock = true;
  showCacheMissNotices = true;
  quietStartup = true;
  showHardwareCursor = true;
  fullscreenExitOutput = "resume-hint";
  terminal.imageWidthCells = 80;
  enableInstallTelemetry = false;
  enableAnalytics = false;
  defaultProjectTrust = "ask";
  treeFilterMode = "no-tools";
  defaultTools = [ "+codemode" ];
  npmCommand = [ "${pkgs.nodejs}/bin/npm" ];

  # OpenAI's model guide: GPT-6.2 Sol for coding and most other work, GPT-6
  # Luna for small repeatable tasks, GPT-6.1 Terra for charts and screenshots.
  # Each role keeps its provider and thinking level.
  subagents = {
    defaultModel = "openai-codex/gpt-6.2-sol";
    defaultThinking = "medium";
    projectRootResolution = "git-root";
    agentOverrides = {
      delegate.disabled = true;
      "codex-exec".disabled = true;
      "codex-exec-writer".disabled = true;
      "cursor-agent".disabled = true;
      "cursor-agent-writer".disabled = true;
      scout = {
        # Async scouts still notify Pi; request a visible tab per launch.
        machine = false;
        model = "openai-codex/gpt-6-luna";
        thinking = "low";
      };
      researcher = {
        machine = "local";
        model = "openai-codex/gpt-6.2-sol";
        thinking = "medium";
      };
      "evidence-auditor" = {
        machine = "local";
        model = "openai-codex/gpt-6.2-sol";
        thinking = "high";
      };
      worker = {
        machine = "local";
        model = "openai-codex/gpt-6.2-sol";
        thinking = "high";
        inheritGlobalContext = true;
        skills = [ "repository-workflow" ];
      };
      reviewer = {
        machine = "local";
        model = "openai-codex/gpt-6.2-sol";
        thinking = "high";
      };
      oracle = {
        machine = "local";
        model = "openai-codex/gpt-6.2-sol";
        thinking = "xhigh";
      };
    };
  };

  # Use Sol's live context window so registry updates don't move the percentage.
  compaction.modelOverrides."openai-codex/gpt-6.2-sol".thresholdPercent = 50;

  branchSummary.skipPrompt = true;

  powerline = {
    preset = "default";
    placement = "below";
    layout = {
      left = [
        "path"
        "git"
        "model"
        "thinking"
        "shell_mode"
      ];
      right = [
        "token_in"
        "token_out"
        "context_pct"
        "cost"
        "queue"
      ];
      secondary = [ "extension_statuses" ];
    };
    secondaryOverflow = "drop";
    path.mode = "basename";
    # Poll the branch only: no background `git status --porcelain` calls.
    git.polling = "branch";
    git.statusTtlMs = 15000;
    model.showThinkingLevel = false;
    context.format = "tokens";
    cost.subscriptionDisplay = "reported-cost";
    pills = true;
    nerdFonts = true;
    bold = true;
    alwaysShowTokens = true;
    pillBackground = "terminal:background";
    pillForeground = "terminal:foreground";
    pillGroups = [
      [
        "token_in"
        "token_out"
        "context_pct"
      ]
      [
        "model"
        "thinking"
      ]
      [
        "path"
        "git"
      ]
    ];
    pillColors = powerlinePillColors;
    pillTextColors = lib.mapAttrs (_: _: "terminal:black") powerlinePillColors;
  };

  sessions = {
    index.dir = "~/.pi/agent/pi-sessions";
    messaging.enable = false;
    subagents.enable = false;
    handoff.enable = false;
    autoTitle = {
      # The session's own model, so titles never fall back across providers.
      model = "session";
      thinkingLevel = "off";
      refreshTurns = 12;
      tokenBudget = 512;
    };
  };

  retry.maxRetries = 2;
}
