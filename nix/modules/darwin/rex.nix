{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.rex;
  primaryUser = config.system.primaryUser;
in
{
  options.dotfiles.rex = {
    tailnetEnable = lib.mkOption {
      type = lib.types.bool;
      default = config.profile.name == "personal";
      description = "Whether Rex serves its bundled server on the authenticated tailnet";
    };
  };

  config = {
    # The app reports itself as "Rex" since snapshot 2041 (preview.32);
    # older builds report "Rex Beta".
    dotfiles.yabai.applicationRules = {
      rex-settings = {
        match = {
          app.pattern = "^Rex( Beta)?$";
          title.pattern = "^Settings - ";
        };
        effects.manage = false;
      };
    }
    // lib.optionalAttrs config.dotfiles.yabai.fixedSpaceTargets {
      rex = {
        match.app.pattern = "^Rex( Beta)?$";
        effects = {
          space.index = 3;
          follow = true;
        };
      };
    };

    fonts.packages = [ pkgs.nerd-fonts.symbols-only ];

    home-manager.users.${primaryUser}.targets.darwin.defaults."com.superlogical.rex" = {
      "RexAppUpdateChannel" = "snapshot";
      "RexAppUpdateAutomation" = "download";
      SUAutomaticallyUpdate = true;
      SUEnableAutomaticChecks = true;
      SUScheduledCheckInterval = 3600.0;

      # Rex's Window menu still assigns Cmd+M even with symbolic hotkey 233 off.
      # Remove that key equivalent without disabling the Minimize menu item.
      NSUserKeyEquivalents.Minimize = "​"; # U+200B (zero-width space)

      "Workspace.appearance" = "dark";
      "Workspace.interfaceStyle" = "useTheme";
      "Workspace.animationStyle" = "snappy";
      "Workspace.tabStyle" = "vertical";
      "Workspace.tabsFillAvailableSpace" = true;
      "Workspace.lastTabCloseBehavior" = "keepSession";
      "Workspace.undoCloseSeconds" = 300;
      "Workspace.sidebarPosition" = "left";
      "Workspace.sidebarTextPointSize" = 15.0;
      "Workspace.appIcon" = "shell";
      "Workspace.appIconVisibility" = "dockAndMenuBar";
      "Workspace.showsWindowOnLaunch" = true;
      "Workspace.usesAdvancedCustomization" = true;
      "Workspace.usesPaneGlass" = true;
      "Workspace.showsSpecularHighlights" = false;
      "Workspace.paneDensity" = "comfortable";
      "Workspace.showsActivePaneBorder" = true;
      "Workspace.activePaneBorderOpacity" = 1.0;
      "Workspace.showsPaneHeaders" = true;
      "Workspace.shellIconTheme" = "default";
      "Workspace.tabIconCount" = 3;
      "Workspace.tabIconTintMode" = "off";
      "Workspace.usesGestures" = true;
      # Scope Ctrl-J/K to list search fields; leave terminal pane navigation alone.
      "Workspace.listSearchVimMotions" = true;

      "Workspace.terminalFontName" = "JetBrains Mono";
      "Workspace.terminalFontPointSize" = 14;
      "Workspace.terminalPaddingY" = 8.0;
      "Workspace.terminalFallbackFontNames" = [ "Symbols Nerd Font Mono" ];
      "Workspace.terminalAllowsLigatures" = true;
      "Workspace.terminalFontSmoothing" = true;
      "Workspace.terminalSmoothScrolling" = true;
      "Workspace.smoothResizeEnabled" = true;
      "Workspace.terminalCursorStyle" = "block";
      # Keep block as the default, but honor Neovim's mode-specific cursor shapes.
      "Workspace.terminalCursorStyleForced" = false;
      "Workspace.terminalSmoothCursorMovement" = true;
      "Workspace.terminalCursorRounded" = true;
      "Workspace.terminalCursorThickness" = 3.0;
      "Workspace.terminalCursorBlinkIntervalMilliseconds" = 500;
      "Workspace.terminalCursorBlinkUsesCustomInterval" = false;
      "Workspace.cursorShadersEnabled" = false;
      "Workspace.cursorShader" = "warp";
      "Workspace.terminalOptionKeyBehavior" = "automatic";
      "Workspace.showsKeySequenceHints" = true;

      # Respect requested split ratios; Balance Splits is still available on demand.
      "Workspace.balancesSplitsOnCreation" = false;
      "Workspace.focusFollowsMouse" = true;
      "Workspace.terminalCopyOnSelect" = true;
      "Workspace.terminalCopyAnimation" = true;
      # Keep faint ANSI and truecolor text readable in the light theme.
      "Workspace.terminalImproveTextContrast" = true;
      "Workspace.terminalBoldBrightColors" = "off";
      # Remap ANSI white and other extended colors to the active theme.
      "Workspace.terminalUseThemePalette" = true;
      "Workspace.terminalUsesDisplayP3" = true;

      "Workspace.notificationPosition" = lib.mkDefault "top-center";
      "Workspace.sidebarShowsActivity" = false;
      "Workspace.activityGrouping" = "priority";
      "Workspace.showsIdleProgramsInActivity" = true;
      "Workspace.showsProgramStatusInTabs" = true;
      "Workspace.showsProgramActivityNotifications" = true;
      "Workspace.showsProgramActivityDockBadge" = true;
      "Workspace.playsProgramActivitySounds" = true;

      "rex.client.remoteControl" = true;
      "rex.developer-mode-enabled" = true;
      "Workspace.experiments.isAdvancedAppearanceEnabled" = true;
      "Workspace.experiments.reflectsHighlightedEdges" = true;
      "Workspace.experiments.terminalGridAnchor" = "bottom";
      "Workspace.experiments.usesNewQuickSwitcher" = true;
      # Prefer Rex's experimental Superlogical pairing network for remote hosts.
      "Workspace.experiments.usesSuperlogicalNetworking" = true;
      "rex.server.tailnet-enabled" = cfg.tailnetEnable;
      "rex.server.automatic-restart-enabled" = true;
      "rex.server.block-plugin-reload-enabled" = false;
      "rex.server.run-mode" = "bundled";
      # Clear the previously managed hosted origin on existing installations too.
      "rex.server.web-client-origin-patterns" = [ ];
      "rex.agents.names-sessions" = false;
    };
  };
}
