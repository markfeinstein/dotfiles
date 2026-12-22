{
  home,
  personal,
  lib,
  pkgs,
}:
let
  settings = config: config.programs.pi-coding-agent.settings;
  extend = modules: (home.extendModules { inherit modules; }).config;
  base = home.config;
  questionSpecs = config: lib.filter (lib.hasInfix "pi-ask-user") (settings config).packages;
  questionPlugin = lib.findFirst (lib.hasSuffix "/index.ts") null (questionSpecs base);

  usage = extend [ { dotfiles.pi.usageDashboard.enable = true; } ];
  isUsage = lib.hasInfix "pi-usage-extension";
  usageSpecs = lib.filter isUsage (settings usage).packages;

  superseded = "claude-*-4|claude-*-4-*|gpt-4*|o[0-9]*|gpt-5|gpt-5-*|gpt-5.[0-4]*";
  supersededIds = "!(${superseded})";
  hiddenProvider = extend [ { dotfiles.pi.hiddenModels.providers = [ "claude-code" ]; } ];
  hiddenIdsOnHiddenProvider = extend [
    {
      dotfiles.pi.hiddenModels = {
        providers = [ "claude-code" ];
        idsByProvider.claude-code = [ "default" ];
      };
    }
  ];
  allModels = extend [
    {
      dotfiles.pi.hiddenModels = {
        providers = [ ];
        ids = [ ];
        idsByProvider = { };
      };
    }
  ];
  personalScopeOverride =
    (personal.extendModules {
      modules = [ { dotfiles.pi.settings.enabledModels = [ "openai-codex/*" ]; } ];
    }).config;

  bridge = settings (extend [ { dotfiles.pi.claudeBridge.enable = true; } ]);
  bridgeSpec = "npm:pi-claude-bridge";
  powerlineSpec = "git:github.com/markfeinstein/pi-powerline-footer";
  updateScript = config: config.home.activation.updatePiPackages.data;
  updatesOne = spec: script: lib.hasInfix "update ${lib.escapeShellArg spec}" script;
  onlineUpdate = updateScript base;
  offlineUpdate = updateScript (extend [ { dotfiles.pi.packageUpdates = "offline"; } ]);
  offlineBridgeUpdate = updateScript (extend [
    {
      dotfiles.pi.packageUpdates = "offline";
      dotfiles.pi.claudeBridge.enable = true;
    }
  ]);
  bridgeOverride = settings (extend [
    {
      dotfiles.pi.claudeBridge.enable = true;
      dotfiles.pi.settings = {
        defaultModel = "claude-sonnet-5-5";
        subagents.agentOverrides.oracle.thinking = "xhigh";
      };
    }
  ]);
  bridgeRoles = {
    scout = [
      "haiku"
      "low"
    ];
    researcher = [
      "sonnet"
      "medium"
    ];
    worker = [
      "sonnet"
      "high"
    ];
    reviewer = [
      "opus"
      "high"
    ];
    evidence-auditor = [
      "opus"
      "high"
    ];
    oracle = [
      "opus"
      "high"
    ];
  };
  bridgeRoleChecks = lib.all (
    role:
    let
      agent = bridge.subagents.agentOverrides.${role};
      expected = bridgeRoles.${role};
    in
    agent.model == "claude-bridge/claude-${builtins.elemAt expected 0}-5-5"
    && agent.thinking == builtins.elemAt expected 1
    && agent.machine == (if role == "scout" then false else "local")
  ) (builtins.attrNames bridgeRoles);
in
assert (settings base).powerline.git.polling == "branch";
assert (settings base).sessions.autoTitle.model == "session";
assert lib.assertMsg (questionPlugin != null) "Pi must load the pi-ask-user extension entry point";
assert lib.all (config: (questionSpecs config) == [ questionPlugin ]) [
  base
  personal.config
];
assert lib.all
  (
    config:
    !(lib.any (lib.hasInfix "rpiv-ask-user-question") (settings config).packages)
    && !(config.home.file ? ".config/rpiv-ask-user-question/config.json")
  )
  [
    base
    personal.config
  ];
assert !(lib.any isUsage (settings base).packages);
assert builtins.length usageSpecs == 1;
assert lib.hasPrefix builtins.storeDir (builtins.head usageSpecs);
assert (settings base).enabledModels == [ "*/${supersededIds}" ];
assert
  (settings personal.config).enabledModels == [
    "{?(!(anthropic|claude-bridge|claude-code|openai-codex))/!(${superseded}|*claude-*),openai-codex/!(${superseded}|*claude-*|gpt-5.6-sol|gpt-5.6-terra)}"
  ];
assert (settings personal.config).defaultProvider == "openai-codex";
assert (settings personal.config).defaultModel == "gpt-6.3-astra";
assert (settings personal.config).defaultThinkingLevel == "medium";
assert (settings hiddenProvider).enabledModels == [ "@(!(claude-code))/${supersededIds}" ];
assert
  (settings hiddenIdsOnHiddenProvider).enabledModels == (settings hiddenProvider).enabledModels;
assert !((settings allModels) ? enabledModels);
assert (settings personalScopeOverride).enabledModels == [ "openai-codex/*" ];
assert !(lib.any (lib.hasPrefix bridgeSpec) (settings base).packages);
assert builtins.elem powerlineSpec (settings base).packages;
assert !(lib.any (lib.hasPrefix "${powerlineSpec}@") (settings base).packages);
# Offline activation still moves the floating packages; online needs no extra step.
assert !(updatesOne powerlineSpec onlineUpdate);
assert updatesOne powerlineSpec offlineUpdate;
assert !(updatesOne bridgeSpec offlineUpdate);
assert updatesOne powerlineSpec offlineBridgeUpdate;
assert updatesOne bridgeSpec offlineBridgeUpdate;
assert lib.hasInfix "PI_OFFLINE=1 " offlineBridgeUpdate;
assert (settings base).defaultProvider == "openai-codex";
assert lib.count (lib.hasPrefix "npm:pi-claude-bridge") bridge.packages == 1;
assert builtins.elem bridgeSpec bridge.packages;
assert builtins.elem "git:github.com/earendil-works/pi-claude-code" bridge.packages;
assert bridge.enabledModels == [ "@(!(claude-code))/${supersededIds}" ];
assert bridge.defaultProvider == "claude-bridge";
assert bridge.defaultModel == "claude-opus-5-5";
assert bridge.defaultThinkingLevel == "high";
assert
  bridge.modelThinkingLevels == {
    "claude-bridge/claude-opus-5-5" = "high";
    "claude-bridge/claude-sonnet-5-5" = "medium";
  };
assert bridge.subagents.defaultModel == "claude-bridge/claude-sonnet-5-5";
assert bridge.subagents.defaultThinking == "medium";
assert lib.assertMsg bridgeRoleChecks "Bridge role models or inherited role settings changed";
assert bridge.subagents.agentOverrides.worker.inheritGlobalContext;
assert bridge.subagents.agentOverrides.worker.skills == [ "repository-workflow" ];
assert bridge.subagents.agentOverrides.delegate.disabled;
assert bridgeOverride.defaultModel == "claude-sonnet-5-5";
assert bridgeOverride.defaultProvider == "claude-bridge";
assert bridgeOverride.subagents.agentOverrides.oracle.thinking == "xhigh";
assert bridgeOverride.subagents.agentOverrides.oracle.model == "claude-bridge/claude-opus-5-5";
pkgs.runCommand "pi-profile-options-check" { } ''
  test -f ${builtins.head usageSpecs}/package.json
  test -f ${questionPlugin}
  touch "$out"
''
