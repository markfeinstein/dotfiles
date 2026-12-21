{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.pi;
  jsonFormat = pkgs.formats.json { };
  agentsRoot = ../../../agents;
  skillsRoot = agentsRoot + "/skills";
  availableSkills = lib.filterAttrs (
    name: type: type == "directory" && builtins.pathExists (skillsRoot + "/${name}/SKILL.md")
  ) (builtins.readDir skillsRoot);

  listRelativeFiles =
    root: relative:
    let
      directory = if relative == "" then root else root + "/${relative}";
      entries = builtins.readDir directory;
    in
    lib.concatMap (
      name:
      let
        child = if relative == "" then name else "${relative}/${name}";
      in
      if entries.${name} == "directory" then
        listRelativeFiles root child
      else
        lib.optional (entries.${name} == "regular") child
    ) (builtins.attrNames entries);

  isRuntimeSkillFile =
    relative:
    !(lib.any (directory: relative == directory || lib.hasPrefix "${directory}/" relative) [
      "eval-results"
      "evals"
      "tests"
    ]);

  commonSkills = [
    "agent-skill-engineering"
    "repository-workflow"
    "coordinator-workflow"
    "pull-request-workflow"
    "human-writing"
    "posting-review"
    "code-review"
    "requirements-workflow"
    "diagnosing"
  ];
  selectedSkills = lib.unique (commonSkills ++ cfg.skills);
  # Skills whose scripts read files beside them install as one directory
  # link: Node resolves a per-file store link, so code-review's helper would
  # look for ../policy.json in /nix. Profiles cannot add files to these.
  directorySkills = lib.filter (name: builtins.elem name [ "code-review" ]) selectedSkills;
  selectedSkillFiles = lib.concatMap (
    name:
    map (relative: {
      inherit name relative;
    }) (lib.filter isRuntimeSkillFile (listRelativeFiles (skillsRoot + "/${name}") ""))
  ) (lib.subtractLists directorySkills selectedSkills);

  instructionsFile = agentsRoot + "/global-instructions.md";

  # Tracks the fork's default branch; see latestPackageSpecs.
  powerlinePackageSource = "git:github.com/markfeinstein/pi-powerline-footer";
  commonPackageSpecs = [
    powerlinePackageSource
    "npm:@aliou/pi-guardrails"
    # Load only the extension, not the bundled decision-gating skill.
    "${pkgs.callPackage ../../packages/pi-ask-user.nix { }}/index.ts"
    (toString (pkgs.callPackage ../../packages/rpiv-todo.nix { }))
    "git:github.com/earendil-works/pi-claude-code"
    "npm:pi-intercom"
    "npm:pi-sessions"
    cfg.subagentPackageSpec
    "npm:pi-web-access"
  ];
  # Shared grounded-compaction settings. Profiles supply the model presets.
  groundedCompactionConfig = lib.recursiveUpdate {
    includeFilesTouched = {
      inCompactionSummary = "writer";
      inBranchSummary = "writer";
    };
    enforceCompactionMandatoryReading = false;
    enforceBranchMandatoryReading = false;
    # Pi's own per-result cap, so summary requests stay the size they are today.
    toolResultChars = 2000;
    # Keep earlier user messages word for word beside the summary, as Codex does.
    verbatimUserMessageTokens = 20000;
    verbatimUserMessageFlagChars = 8000;
  } cfg.groundedCompaction.config;
  optionalPackageSpecs =
    lib.optional cfg.claudeBridge.enable cfg.claudeBridge.packageSpec
    ++ lib.optional cfg.usageDashboard.enable (
      toString (pkgs.callPackage ../../packages/pi-usage-extension.nix { })
    )
    ++ lib.optional cfg.groundedCompaction.enable (
      toString (
        pkgs.callPackage ../../packages/pi-grounded-compaction.nix {
          config = groundedCompactionConfig;
        }
      )
    );
  packageSpecs = lib.unique (commonPackageSpecs ++ optionalPackageSpecs ++ cfg.packageSpecs);
  # Unpinned packages that every activation moves to their newest release,
  # even when packageUpdates is offline. A pinned override stays put.
  latestPackageSpecs = [
    powerlinePackageSource
  ]
  ++ lib.optional cfg.claudeBridge.enable cfg.claudeBridge.packageSpec;
  commonExtraPackages = [
    pkgs.claude-code
    pkgs.nodejs
    pkgs.bun
    pkgs.git
    pkgs.ffmpeg
    pkgs.yt-dlp
  ];
  piExtraPackages = commonExtraPackages ++ cfg.extraPackages;
  piAcpPackage = pkgs.callPackage ../../packages/pi-acp.nix { };
  piAcpSolidcraft = pkgs.writeShellApplication {
    name = "pi-acp-solidcraft";
    text = ''
      export PI_ACP_COMMAND=${lib.escapeShellArg "${piAcpPackage}/bin/pi-acp"}
      export PI_ACP_PI_COMMAND=${lib.escapeShellArg "${pkgs.pi-coding-agent}/bin/pi"}
      ${lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ../../../bin/pi-acp-solidcraft)}
    '';
  };
  rosePineVariants = [
    "rose-pine"
    "rose-pine-moon"
    "rose-pine-dawn"
  ];
  roseThemes = lib.genAttrs rosePineVariants (
    variant: import ../../lib/pi-rose-theme.nix { inherit variant; }
  );
  baseSettings = import ./pi/settings.nix { inherit lib pkgs; };

  # One blocklist written as an enabledModels allowlist glob, so newly released
  # models appear without an edit. Pi matches it with minimatch against
  # provider/id as well as bare ids. A leading "!" would negate the whole
  # pattern, so wrap the provider exclusion in a second extglob.
  modelScopeSettings =
    let
      inherit (cfg.hiddenModels) providers ids idsByProvider;
      scopedIds = lib.filterAttrs (
        provider: excluded: excluded != [ ] && !(builtins.elem provider (map lib.toLower providers))
      ) idsByProvider;
      blocked = providers ++ builtins.attrNames scopedIds;
      alternatives = patterns: "(" + lib.concatStringsSep "|" patterns + ")";
      idPattern = excluded: if excluded == [ ] then "*" else "!${alternatives excluded}";
      # With provider-specific rules, "?" also tells Pi this is a glob even if
      # every excluded id is literal. Provider names are never empty.
      wrapper = if scopedIds == { } then "@" else "?";
      providerPattern = if blocked == [ ] then "*" else "${wrapper}(!${alternatives blocked})";
      fallback = "${providerPattern}/${idPattern ids}";
      rules = lib.mapAttrsToList (
        provider: excluded: "${provider}/${idPattern (ids ++ excluded)}"
      ) scopedIds;
      # One brace glob keeps model order and avoids warnings for unavailable providers.
      scope = if rules == [ ] then fallback else "{${lib.concatStringsSep "," ([ fallback ] ++ rules)}}";
    in
    lib.optionalAttrs (blocked != [ ] || ids != [ ]) { enabledModels = [ scope ]; };

  # Bridge model defaults for fresh sessions and native subagent roles. Only
  # models change; inherited role tools, skills, placement and limits remain.
  # Profile settings still win. Existing sessions keep their recorded provider.
  claudeBridgeModel = family: "claude-bridge/claude-${family}-5-5";
  claudeBridgeSettings = lib.optionalAttrs cfg.claudeBridge.enable {
    defaultProvider = "claude-bridge";
    defaultModel = "claude-opus-5-5";
    defaultThinkingLevel = "high";
    modelThinkingLevels = {
      ${claudeBridgeModel "opus"} = "high";
      ${claudeBridgeModel "sonnet"} = "medium";
    };
    subagents = {
      defaultModel = claudeBridgeModel "sonnet";
      agentOverrides = {
        scout.model = claudeBridgeModel "haiku";
        researcher.model = claudeBridgeModel "sonnet";
        worker.model = claudeBridgeModel "sonnet";
        reviewer.model = claudeBridgeModel "opus";
        "evidence-auditor".model = claudeBridgeModel "opus";
        oracle = {
          model = claudeBridgeModel "opus";
          # The interactive Opus effort, not the GPT oracle's xhigh.
          thinking = "high";
        };
      };
    };
  };

  piSettings =
    lib.foldl' lib.recursiveUpdate baseSettings [
      modelScopeSettings
      claudeBridgeSettings
      cfg.settings
    ]
    // {
      packages = packageSpecs;
    };

  offlinePackageUpdates = cfg.packageUpdates == "offline";
  dryRunPackageUpdateMessage =
    if offlinePackageUpdates then
      "Would reconcile cached Pi extension packages offline, then update ${lib.concatStringsSep ", " latestPackageSpecs}, each with a five-minute deadline"
    else
      "Would update managed Pi extension packages with a five-minute deadline";

  mcpPermissionConfig = jsonFormat.generate "mcp-permissions.json" {
    trustedServers = cfg.mcpPermissions.trustedServers;
  };

  guardrailsConfig = pkgs.writeText "guardrails.json" (
    builtins.toJSON (import ./pi/guardrails.nix { inherit (cfg.guardrails) gateInfraChanges; })
  );

  skillFiles =
    builtins.listToAttrs (
      map (
        entry:
        lib.nameValuePair ".agents/skills/${entry.name}/${entry.relative}" {
          source = skillsRoot + "/${entry.name}/${entry.relative}";
        }
      ) selectedSkillFiles
    )
    // lib.genAttrs (map (name: ".agents/skills/${name}") directorySkills) (target: {
      source = builtins.path {
        path = skillsRoot + "/${baseNameOf target}";
        name = "skill-${baseNameOf target}";
        filter =
          path: _:
          isRuntimeSkillFile (
            lib.removePrefix "${toString skillsRoot}/${baseNameOf target}/" (toString path)
          );
      };
    });
in
{
  options.dotfiles.pi = {
    enable = lib.mkEnableOption "Pi coding-agent workflow" // {
      default = true;
    };

    settings = lib.mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = "Profile-mergeable Pi settings excluding package specs";
    };

    packageSpecs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Profile-specific floating Pi package specs added to the common suite";
    };

    subagentPackageSpec = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = toString pkgs.pi-subagents;
      defaultText = lib.literalExpression "toString pkgs.pi-subagents";
      description = "Single pi-subagents package source. The default builds the newest upstream release tag with nix/patches/pi-subagents applied; override it instead of adding another copy";
    };

    subagentConfig = lib.mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = "Profile-mergeable overrides for pi-subagents runtime configuration";
    };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Profile-specific packages added to Pi's common wrapped PATH";
    };

    skills = lib.mkOption {
      type = lib.types.listOf (lib.types.enum (builtins.attrNames availableSkills));
      default = [ ];
      description = "Profile-specific skills added to the common store-managed skill set";
    };

    solidcraft.enable = lib.mkEnableOption "the SolidCraft Pi ACP bridge";

    hiddenModels = {
      providers = lib.mkOption {
        type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._-]+");
        default = [ ];
        description = "Providers hidden from Pi model selection and cycling, such as one that duplicates another provider's models";
      };

      ids = lib.mkOption {
        type = lib.types.listOf (lib.types.strMatching "[^|()/]+");
        default = [
          "claude-*-4"
          "claude-*-4-*"
          "gpt-4*"
          "o[0-9]*"
          "gpt-5"
          "gpt-5-*"
          "gpt-5.[0-4]*"
        ];
        description = ''
          Minimatch globs for superseded model ids hidden from Pi model selection
          and cycling. Rendered with the other exclusions into one
          `enabledModels` pattern; an explicit `settings.enabledModels` replaces it.
        '';
      };

      idsByProvider = lib.mkOption {
        type =
          lib.types.addCheck (lib.types.attrsOf (lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._-]+")))
            (
              rules: lib.all (provider: builtins.match "[a-z0-9._-]+" provider != null) (builtins.attrNames rules)
            );
        default = { };
        description = "Additional exact model IDs hidden from Pi model selection and cycling, keyed by lowercase provider name";
      };
    };

    claudeBridge = {
      enable = lib.mkEnableOption ''
        the pi-claude-bridge provider as the default for fresh sessions and
        native subagent roles. The legacy claude-code provider stays installed
        for existing histories but is hidden from model selection
      '';

      packageSpec = lib.mkOption {
        type = lib.types.nonEmptyStr;
        default = "npm:pi-claude-bridge";
        description = ''
          pi-claude-bridge package source. The unpinned default moves to the
          newest npm release on every activation, even when packageUpdates is
          offline; a versioned spec such as `npm:pi-claude-bridge@0.13.2` pins it
        '';
      };
    };

    usageDashboard.enable = lib.mkEnableOption "the pinned @mturley/pi-usage-extension provider usage dashboard";

    groundedCompaction = {
      enable = lib.mkEnableOption ''
        the pinned pi-grounded-compaction package, which writes compaction
        summaries with the configured model presets and keeps earlier user
        messages and a files-touched list. It replaces Pi's summarizer, so no
        other extension may return a compaction result
      '';

      config = lib.mkOption {
        inherit (jsonFormat) type;
        default = { };
        description = ''
          Settings merged over the shared defaults and written as the
          extension's config.json, typically `defaultPreset`,
          `largeContextPreset` and `presets`. A preset model that cannot be
          resolved or authenticated falls back to the session's model
        '';
      };
    };

    guardrails.gateInfraChanges = lib.mkEnableOption ''
      guardrails confirmation for live infrastructure changes: kubectl, Terraform
      and Helm mutations, AWS and Google Cloud writes, and copies into buckets.
      Dry runs and reads are not gated
    '';

    packageUpdates = lib.mkOption {
      type = lib.types.enum [
        "update"
        "offline"
      ];
      default = "update";
      description = ''
        How activation runs `pi update --extensions`. `update` may fetch newer
        floating package versions; `offline` sets PI_OFFLINE=1 so activation
        only reconciles cached packages, leaving upgrades to an explicit
        `pi update`. Either way, activation updates the powerline footer and,
        when enabled, Claude Bridge to their newest releases.
      '';
    };

    mcpPermissions.trustedServers = lib.mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = ''
        Exact non-secret MCP server identity policies. Each server pins
        `exactUrl` (HTTPS) or `exactCommand`/`exactArgs` (stdio). Optional
        `readOnlyTools` lists exact tool names to treat as reads when the server
        omits `readOnlyHint`; explicit non-read or destructive hints still prompt.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Every profile installs Rex, so pin its public docs endpoint once. Only
    # non-destructive annotated reads pass; profiles can still override it.
    dotfiles.pi.mcpPermissions.trustedServers.superlogical.exactUrl =
      lib.mkDefault "https://www.superlogical.com/rex/community-mcp";

    # Bridge serves the same Claude models, so hide the duplicate legacy ones.
    dotfiles.pi.hiddenModels.providers = lib.mkIf cfg.claudeBridge.enable [ "claude-code" ];

    assertions = [
      {
        assertion = lib.all (name: builtins.hasAttr name availableSkills) selectedSkills;
        message = "dotfiles.pi.skills contains an unavailable skill";
      }
    ];

    programs.pi-coding-agent = {
      enable = true;
      package = pkgs.pi-coding-agent;
      extraPackages = piExtraPackages;
      mutableSettings = false;
      settings = piSettings;
      keybindings = {
        # A single Escape no longer interrupts; the double-escape-interrupt
        # extension stops a run on two quick Escapes instead.
        "app.interrupt" = [ "alt+x" ];
        "app.thinking.cycle" = [ "ctrl+t" ];
        "app.thinking.toggle" = [ "shift+tab" ];
        "tui.editor.historyPrevious" = [ "alt+p" ];
        "tui.editor.historyNext" = [ "alt+n" ];
      };
      context = instructionsFile;
    };

    home = {
      packages = lib.optional cfg.solidcraft.enable piAcpPackage;

      file = {
        ".agents/AGENTS.md".source = instructionsFile;
        ".pi/agent/themes/rose-pine.json".text = builtins.toJSON roseThemes."rose-pine";
        ".pi/agent/themes/rose-pine-moon.json".text = builtins.toJSON roseThemes."rose-pine-moon";
        ".pi/agent/themes/rose-pine-dawn.json".text = builtins.toJSON roseThemes."rose-pine-dawn";
        ".pi/agent/extensions/powerline-footer/theme.json".text = builtins.toJSON {
          icons.branch = "󰘬";
        };
        ".pi/agent/extensions/double-escape-interrupt.ts".source =
          agentsRoot + "/extensions/double-escape-interrupt.ts";
        ".pi/agent/extensions/hash-edit.ts".source = agentsRoot + "/extensions/hash-edit.ts";
        ".pi/agent/extensions/mcp-permissions.ts".source = agentsRoot + "/extensions/mcp-permissions.ts";
        ".pi/agent/extensions/mcp-permissions.json".source = mcpPermissionConfig;
        ".pi/agent/prompts/review-only.md".source = agentsRoot + "/prompts/review-only.md";
        ".pi/agent/prompts/ship.md".source = agentsRoot + "/prompts/ship.md";
        ".pi/agent/prompts/handoff.md".source = agentsRoot + "/prompts/handoff.md";
        ".pi/agent/prompts/vault-review.md".source = agentsRoot + "/prompts/vault-review.md";
        ".config/rpiv-todo/config.json".text = builtins.toJSON {
          maxWidgetLines = 8;
          guidance = {
            promptSnippet = "Track milestones and handoffs when a durable checklist helps";
            promptGuidelines = [
              "Use todos for independently verifiable milestones, handoffs, or work likely to be interrupted. Skip them for short inspect-change-verify tasks."
              "Track the outcome, not each tool call. Keep at most one milestone in progress. Mark it complete only after verification; leave incomplete or failing work open."
              "When marking a task in_progress, pass activeForm, a short present-continuous label such as 'running tests'."
              "Call todo directly, not as tools.todo inside codemode; the user's todo panel redraws only after a direct call."
              "Before the final reply, reconcile the list: mark verified items completed and name any left open."
              "Before unrelated work, start a new session or reconcile the old list; clear it only after earlier tool calls have settled."
            ];
          };
        };
        ".pi/web-search.json".text = builtins.toJSON {
          allowBrowserCookies = false;
        };
        ".pi/agent/intercom/config.json".text = builtins.toJSON {
          brokerCommand = "${pkgs.bun}/bin/bun";
          brokerArgs = [ ];
          confirmSend = false;
          replyHint = true;
        };
        ".pi/agent/extensions/subagent/config.json".text = builtins.toJSON (
          lib.recursiveUpdate {
            # Per-run concurrency, not a cross-run fleet-wide hard cap.
            globalConcurrencyLimit = 3;
            activeRunsPrompt = true;
            asyncWidget = false;
            checkpointBeforeDeadlineMs = 300000;
            inlineToolDisplay = "summary";
            maxActiveAsyncRunsPerSession = 2;
            maxSubagentDepth = 1;
            maxSubagentSpawnsPerRun = 64;
            maxSubagentSpawnsPerSession = 256;
            timeoutMs = 3600000;
            worktreeProvider = "worktrunk";
          } cfg.subagentConfig
        );
        ".pi/agent/npm/node_modules/pi-web-access/node_modules/@earendil-works/pi-coding-agent".source =
          "${pkgs.pi-coding-agent}/lib/node_modules/pi-monorepo";
      }
      // skillFiles
      // lib.optionalAttrs cfg.solidcraft.enable {
        ".local/bin/pi-acp-solidcraft".source = "${piAcpSolidcraft}/bin/pi-acp-solidcraft";
      };

      activation = {
        writePiGuardrailsConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          $DRY_RUN_CMD install -d -m 0700 "$HOME/.pi/agent/extensions"
          $DRY_RUN_CMD rm -f "$HOME/.pi/agent/extensions/guardrails.json"
          $DRY_RUN_CMD install -m 0600 ${guardrailsConfig} "$HOME/.pi/agent/extensions/guardrails.json"
        '';

        updatePiPackages =
          lib.hm.dag.entryAfter
            [
              "linkGeneration"
              "writePiGuardrailsConfig"
            ]
            ''
              if [ -n "''${DRY_RUN_CMD:-}" ]; then
                echo ${lib.escapeShellArg dryRunPackageUpdateMessage}
              else
                # Set inside the hook: Home Manager's sanitized environment
                # drops flags supplied by the caller.
                PATH=${lib.escapeShellArg (lib.makeBinPath piExtraPackages)}:$PATH \
                  ${lib.optionalString offlinePackageUpdates "PI_OFFLINE=1 "}NPM_CONFIG_UPDATE_NOTIFIER=false \
                  ${pkgs.coreutils}/bin/timeout --signal=TERM --kill-after=10s 300s \
                  ${lib.getExe config.programs.pi-coding-agent.package} update --extensions
              ${lib.optionalString offlinePackageUpdates (
                lib.concatMapStrings (spec: ''
                  # Online even in offline mode. A failed fetch keeps the
                  # installed copy rather than failing activation.
                  PATH=${lib.escapeShellArg (lib.makeBinPath piExtraPackages)}:$PATH \
                    NPM_CONFIG_UPDATE_NOTIFIER=false \
                    ${pkgs.coreutils}/bin/timeout --signal=TERM --kill-after=10s 300s \
                    ${lib.getExe config.programs.pi-coding-agent.package} update ${lib.escapeShellArg spec} \
                    || echo ${lib.escapeShellArg "warning: could not update ${spec}; keeping the installed copy"} >&2
                '') latestPackageSpecs
              )}
              fi
            '';
      };
    };
  };
}
