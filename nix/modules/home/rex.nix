{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.rex;
  theme = import ../../lib/theme.nix;
  terminalColors = import ../../lib/terminal-colors.nix;
  hexByte = value: lib.fixedWidthString 2 "0" (lib.toLower (lib.toHexString value));
  rgb =
    red: green: blue:
    "#${hexByte red}${hexByte green}${hexByte blue}";
  xtermLevels = [
    0
    95
    135
    175
    215
    255
  ];
  xtermExtendedPalette =
    lib.concatMap (
      red: lib.concatMap (green: map (blue: rgb red green blue) xtermLevels) xtermLevels
    ) xtermLevels
    ++ map (
      index:
      let
        value = 8 + 10 * index;
      in
      rgb value value value
    ) (lib.range 0 23);
  extendedPaletteLines = lib.imap0 (
    offset: color: "palette = ${toString (offset + 16)}=${color}"
  ) xtermExtendedPalette;
  mkRexTheme =
    variant:
    let
      terminal = theme.terminal variant;
      paletteLines = lib.imap0 (index: color: "palette = ${toString index}=${color}") terminal.ansi;
    in
    pkgs.writeText "rex-${variant}" (
      lib.concatStringsSep "\n" (
        paletteLines
        ++ extendedPaletteLines
        ++ [
          "background = ${terminal.background}"
          "foreground = ${terminal.foreground}"
          "cursor-color = ${terminal.cursor}"
          "cursor-text = ${terminal.cursorText}"
          "selection-background = ${terminal.selectionBackground}"
          "selection-foreground = ${terminal.selectionForeground}"
        ]
      )
      + "\n"
    );
  rexRosePineTheme = mkRexTheme "rose-pine";
  rexRosePineMoonTheme = mkRexTheme "rose-pine-moon";
  rexRosePineDawnTheme = mkRexTheme "rose-pine-dawn";
  rexDarkThemeName =
    if config.dotfiles.theme.darkVariant == "rose-pine-moon" then "Rose Pine Moon" else "Rose Pine";
  rexOtherDarkThemeName =
    if config.dotfiles.theme.darkVariant == "rose-pine-moon" then "Rose Pine" else "Rose Pine Moon";
  selectRexFzfColors = ''
    export DOTFILES_FZF_COLORS=${lib.escapeShellArg terminalColors.fzf}
  '';

  managedLazygit = config.programs.lazygit.package;
  managedNeovim = config.programs.neovim.finalPackage;
  rexPicker = pkgs.rex-picker;
  rexBundledCli = cfg.bundledCliPath;
  rexConfigSource =
    pkgs.runCommand "dotfiles-rex-config"
      {
        rexCapture = lib.getExe rexCli;
        scrollbackEditor = lib.getExe managedNeovim;
        terminalCommand = lib.getExe pkgs.nushell;
        sshKeyManager = lib.getExe rexSshKeyManager;
        nvimSessionsDir = lib.generators.toLua { } "${config.xdg.stateHome}/nvim/rex-sessions";
      }
      ''
        cp -R ${../../../rex} "$out"
        chmod -R u+w "$out"
        substituteInPlace "$out/modules/navigation.lua" \
          --replace-fail '@yabai@' "${config.home.profileDirectory}/bin/yabai"
        substituteInPlace "$out/init.lua" \
          --replace-fail '@rex_capture@' "$rexCapture" \
          --replace-fail '@scrollback_editor@' "$scrollbackEditor" \
          --replace-fail '@terminal_command@' "$terminalCommand" \
          --replace-fail '@ssh_key_manager@' "$sshKeyManager" \
          --replace-fail '"@nvim_sessions_dir@"' "$nvimSessionsDir" \
          --replace-fail \
            'local password_picker_enabled = false' \
            'local password_picker_enabled = ${if cfg.passwordPicker.enable then "true" else "false"}'
      '';

  rexHistoryPicker = pkgs.writeShellApplication {
    name = "rex-history-picker";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.fzf
      pkgs.nushell
      managedNeovim
    ];
    text = ''
      export REX_BIN_PATH=${lib.escapeShellArg rexBundledCli}
      export FZF_BIN_PATH=${lib.escapeShellArg (lib.getExe pkgs.fzf)}
      export EDITOR=${lib.escapeShellArg (lib.getExe managedNeovim)}
      ${selectRexFzfColors}
      exec ${lib.getExe pkgs.nushell} --no-config-file ${../../../bin/rex/history-picker.nu} "$@"
    '';
  };
  rexSshKeyManager = pkgs.writeShellApplication {
    name = "rex-ssh-key-manager";
    runtimeInputs = [
      pkgs._1password-cli
      pkgs.coreutils
      pkgs.fzf
      pkgs.jq
      pkgs.nushell
      pkgs.openssh
    ];
    text = ''
      exec ${lib.getExe pkgs.nushell} --no-config-file ${../../../bin/rex/ssh-key-manager.nu} "$@"
    '';
  };
  rexCli = pkgs.writeShellApplication {
    name = "rex";
    text = ''
      rex=${lib.escapeShellArg rexBundledCli}
      if [[ ! -x "$rex" ]]; then
        echo "rex: bundled CLI is not installed at $rex" >&2
        exit 127
      fi
      exec "$rex" "$@"
    '';
  };
  rexOpen = pkgs.writeShellApplication {
    name = "rex-open";
    text = ''
      exec ${lib.getExe rexCli} --autostart=false open -- "$@"
    '';
  };
  rexRebuild = pkgs.writeShellApplication {
    name = "rex-rebuild";
    runtimeInputs = [
      rexCli
      pkgs.jq
      pkgs.gawk
    ];
    text = builtins.readFile ../../../bin/rex/rebuild;
  };
  rexAcceptWorker = pkgs.writeShellApplication {
    name = "rex-accept-worker";
    runtimeInputs = [ rexCli ];
    text = ''exec ${lib.getExe pkgs.python3} ${../../../bin/rex/accept-worker.py} "$@"'';
  };
  rexLazygit = pkgs.writeShellApplication {
    name = "rex-lazygit";
    runtimeInputs = [
      pkgs.git
      managedLazygit
    ];
    text = builtins.readFile ../../../bin/rex/lazygit;
  };
  rexLabelWindow = pkgs.writeShellApplication {
    name = "rex-label-window";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.git
      pkgs.jq
    ];
    text = builtins.readFile ../../../bin/rex/label-window;
  };
in
{
  options.dotfiles.rex = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = pkgs.stdenv.hostPlatform.isDarwin;
      description = "Whether to configure the Rex terminal workflow";
    };

    bundledCliPath = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex";
      description = "Version-matched CLI bundled with Rex.app";
    };

    passwordPicker.enable = lib.mkEnableOption "the personal pass-backed Rex password picker";

    finalConfigSource = lib.mkOption {
      type = lib.types.path;
      readOnly = true;
      description = "Profile-specific store-managed Rex configuration source";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = pkgs.stdenv.hostPlatform.isDarwin;
            message = "dotfiles.rex.enable is supported only on Darwin";
          }
        ];

        # Rex installs and updates its own agent skill (see manageRexClient);
        # a Home Manager copy would block `rex skill setup` as foreign.
        dotfiles.rex.finalConfigSource = rexConfigSource;

        home = {
          # init.lua runs these by bare name on the session's server host.
          packages = [
            rexCli
            rexOpen
            rexPicker
            rexLazygit
            rexAcceptWorker
            rexRebuild
            rexSshKeyManager
          ];
          file = {
            ".local/bin/rex-history-picker".source = lib.getExe rexHistoryPicker;
            ".local/bin/rex-label-window".source = lib.getExe rexLabelWindow;
            ".pi/agent/extensions/rex-model-picker.ts".source = ../../../agents/extensions/rex-model-picker.ts;
            ".pi/agent/extensions/rex-tab-label.ts".source = ../../../agents/extensions/rex-tab-label.ts;
            ".pi/agent/extensions/rex-worker-mute.ts".source = ../../../agents/extensions/rex-worker-mute.ts;
          };
        };

        xdg.configFile = {
          "rex/init.lua" = {
            force = true;
            source = "${rexConfigSource}/init.lua";
          };
          "rex/lib/common.lua".source = "${rexConfigSource}/lib/common.lua";
          "rex/modules/navigation.lua".source = "${rexConfigSource}/modules/navigation.lua";
          "rex/modules/geometry.lua".source = "${rexConfigSource}/modules/geometry.lua";
          "rex/modules/scratch.lua".source = "${rexConfigSource}/modules/scratch.lua";
          "rex/modules/pickers.lua".source = "${rexConfigSource}/modules/pickers.lua";
          "rex/modules/bindings.lua".source = "${rexConfigSource}/modules/bindings.lua";
          "rex/modules/prompts.lua".source = "${rexConfigSource}/modules/prompts.lua";
          "rex/modules/ssh_keys.lua".source = "${rexConfigSource}/modules/ssh_keys.lua";
          "rex/modules/url_picker.lua".source = "${rexConfigSource}/modules/url_picker.lua";
          "rex/themes/Rose Pine".source = rexRosePineTheme;
          "rex/themes/Rose Pine Moon".source = rexRosePineMoonTheme;
          "rex/themes/Rose Pine Dawn".source = rexRosePineDawnTheme;
        };

        programs.nushell.extraConfig = lib.mkAfter (builtins.readFile ./nushell/rex.nu);
        programs.zsh.initContent = lib.mkOrder 950 ''
          if [[ -n "''${REX_BLOCK:-}" && -z "''${BROWSER:-}" ]]; then
            export BROWSER=rex-open
          fi
        '';
        dotfiles.ssh.localIncludes = lib.mkBefore [ "${config.xdg.configHome}/rex/ssh_config" ];

        targets.darwin.defaults."com.superlogical.rex" = {
          "Workspace.newSessionDirectory" = "${config.home.homeDirectory}/dev";
          "Workspace.terminalStartupCommand" = lib.getExe pkgs.nushell;
        };

      }
      {
        home.activation = {
          manageRexClient = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
            (
            rex=${lib.escapeShellArg rexBundledCli}
            ssh_config=${lib.escapeShellArg "${config.home.homeDirectory}/.ssh/config"}
            preference_domain=com.superlogical.rex
            working_status_args='{"dock_badge":false,"notifications":true,"sound":false,"sound_name":"loading","tabs":true}'
            skill_setup() {
              ${pkgs.bash}/bin/bash ${../../../bin/rex/skill-setup} "$rex" ${lib.getExe pkgs.jq} ${pkgs.coreutils}/bin
            }
            rose_pine_themes=(
              ${lib.escapeShellArg "${config.xdg.configHome}/rex/themes/${rexOtherDarkThemeName}"}
              ${lib.escapeShellArg "${config.xdg.configHome}/rex/themes/Rose Pine Dawn"}
              ${lib.escapeShellArg "${config.xdg.configHome}/rex/themes/${rexDarkThemeName}"}
            )

            if [ -n "''${DRY_RUN_CMD:-}" ]; then
              echo "Would remove the Rex tailnet-member access override"
            else
              /usr/bin/defaults delete "$preference_domain" rex.server.tailnet-allow-tailnet-members >/dev/null 2>&1 || true
            fi

            if [ ! -x "$rex" ]; then
              echo "Skipping Rex client setup: bundled CLI is not installed" >&2
            elif [ ! -L "$ssh_config" ]; then
              echo "Refusing Rex client setup without the Home Manager SSH config symlink: $ssh_config" >&2
              exit 1
            elif [ -n "''${DRY_RUN_CMD:-}" ]; then
              "$rex" terminfo setup --dry-run --json
              DRY_RUN_CMD="$DRY_RUN_CMD" skill_setup
              echo "Would reload Rex config when a local server is running"
              echo "Would configure working-status activity and turn off Autobalance splits in each connected Rex app on this Mac"
              echo "Would import the managed Rosé Pine themes in each connected Rex app on this Mac"
            else
              if ! terminfo_output="$("$rex" terminfo setup --json)"; then
                printf '%s\n' "$terminfo_output" >&2
                exit 1
              fi

              # Rex's own skill and hooks for every detected agent harness,
              # replacing only Nix-managed leftovers; never fails activation.
              DRY_RUN_CMD= skill_setup

              # Checking the installed Lua needs no server. Never mistake a bad
              # config for a stopped server, or hide a running server's error.
              if ! config_report="$("$rex" --autostart=false config check 2>&1)"; then
                printf '%s\n' "$config_report" >&2
                exit 1
              fi
              if ! "$rex" --autostart=false ls --json >/dev/null 2>&1; then
                echo "Skipping Rex config reload: no available local server" >&2
              elif ! "$rex" --autostart=false config reload; then
                echo "Rex server rejected the config reload" >&2
                exit 1
              else
                local_apps="$(
                  "$rex" --autostart=false client ls --json 2>/dev/null |
                    ${lib.getExe pkgs.jq} -r '.clients[] | select(.info.kind == "app" and .principal.kind == "peer" and .connection_state == "connected") | .client_id'
                )" || local_apps=""
                for client_id in $local_apps; do
                  if ! "$rex" --autostart=false --timeout 5s -C "$client_id" \
                    do client.setting.notifications.activity.status_working \
                    --args "$working_status_args" >/dev/null 2>&1; then
                    echo "Skipping Rex working-status activity setup: $client_id did not respond" >&2
                  fi

                  # The preference key alone does not reach a running app.
                  if ! "$rex" --autostart=false --timeout 5s -C "$client_id" \
                    do client.setting.interface.splits_focus.autobalance \
                    --args '{"value":false}' >/dev/null 2>&1; then
                    echo "Skipping Rex Autobalance splits setup: $client_id did not respond" >&2
                  fi

                  for theme_path in "''${rose_pine_themes[@]}"; do
                    if ! "$rex" --autostart=false --timeout 5s -C "$client_id" \
                      do client.theme.import path="$theme_path" >/dev/null 2>&1; then
                      echo "Skipping remaining Rex theme imports: $client_id did not respond" >&2
                      break
                    fi
                  done
                done
              fi
            fi
              )
          '';
        };
      }
    ]
  );
}
