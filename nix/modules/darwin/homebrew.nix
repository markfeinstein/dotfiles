{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.homebrew;
  primaryUser = config.system.primaryUser;
  personalTap = pkgs.runCommandLocal "homebrew-dotfiles-tap" { } ''
    cp -R ${../../../homebrew} "$out"
  '';
  navigatorCask = "mark/dotfiles/navigator";
  navigatorCaskToken = "navigator";
  orcaSlicerCask = "orcaslicer@nightly";
  orcaSlicerBaseCask = builtins.head (lib.splitString "@" orcaSlicerCask);
  commonCasks = [
    "alfred"
    "claude"
    "obsidian"
  ];
  applicationCasks = [
    "bartender"
    "tailscale-app"
    "discord"
    "libation"
    {
      name = "solidcraft";
      # Homebrew skips auto-updating casks during bundle upgrades unless they
      # are marked greedy; keep the installed app on the latest cask release.
      greedy = true;
    }
    "mark/dotfiles/mitcad"
    navigatorCask
    "raspberry-pi-imager"
    {
      name = "1password";
      greedy = true;
    }
  ];
  printingCasks = [
    orcaSlicerCask
    "bambu-studio"
  ];
in
{
  options.dotfiles = {
    homebrew = {
      applications.enable = lib.mkOption {
        type = lib.types.bool;
        default = config.profile.name == "personal";
        description = "Whether to install the reviewed personal Homebrew application inventory";
      };
      printing.enable = lib.mkOption {
        type = lib.types.bool;
        default = config.profile.name == "personal";
        description = "Whether to install personal 3D-printing applications and editor support";
      };
    };
    openlogi.enable = lib.mkOption {
      type = lib.types.bool;
      default = config.profile.name == "personal";
      description = "Whether Homebrew installs the personal OpenLogi app and agent";
    };
    masApps.enable = lib.mkEnableOption "the additional reviewed personal Mac App Store inventory";
  };

  config = {
    nix-homebrew.taps = lib.mkIf (config.profile.name == "personal") {
      # nix-homebrew uses the repository name, while Homebrew's tap name omits
      # the conventional "homebrew-" prefix.
      "mark/homebrew-dotfiles" = personalTap;
    };

    homebrew = {
      enable = true;
      enableZshIntegration = true;
      brews = [ ];
      casks =
        commonCasks
        ++ lib.optionals cfg.applications.enable applicationCasks
        ++ lib.optionals cfg.printing.enable printingCasks
        ++ lib.optional config.dotfiles.openlogi.enable "openlogi";
      masApps = {
        "1Password for Safari" = 1569813296;
      }
      // lib.optionalAttrs config.dotfiles.masApps.enable {
        "Obsidian Web Clipper" = 6720708363;
        "TestFlight" = 899247664;
      };
      onActivation = {
        autoUpdate = true;
        upgrade = true;
        cleanup = "uninstall";
        # Set PATH after sudo so Homebrew Bundle can find the mas executable.
        extraEnv.PATH = "${config.homebrew.prefix}/bin:${lib.makeBinPath [ pkgs.mas ]}:/usr/bin:/bin:/usr/sbin:/sbin";
      };
    };

    dotfiles.yabai.applicationRules = lib.mkMerge [
      (lib.mkIf (cfg.applications.enable && config.dotfiles.yabai.fixedSpaceTargets) {
        discord = {
          match.app.pattern = "Discord";
          effects = {
            space.index = 1;
            follow = true;
          };
        };
      })
      (lib.mkIf (cfg.printing.enable && config.dotfiles.yabai.fixedSpaceTargets) {
        orcaslicer = {
          match.app.pattern = "OrcaSlicer";
          effects = {
            space.index = 5;
            follow = true;
          };
        };
      })
    ];

    home-manager.users.${primaryUser} = lib.mkIf cfg.printing.enable {
      programs.neovim = {
        extraPackages = [ pkgs.openscad-lsp ];
        plugins = [ pkgs.vimPlugins.vim-openscad ];
      };
    };

    system.activationScripts.preActivation.text = lib.mkMerge [
      (lib.mkIf cfg.applications.enable ''
        legacy_tap_path=${lib.escapeShellArg "${config.homebrew.prefix}/Library/Taps/mark/dotfiles"}
        navigator_pin_path=${lib.escapeShellArg "${config.homebrew.prefix}/var/homebrew/pinned_casks/${navigatorCaskToken}"}

        if [ -L "$legacy_tap_path" ]; then
          rm "$legacy_tap_path"
        elif [ -d "$legacy_tap_path" ]; then
          rm -r "$legacy_tap_path"
        elif [ -e "$legacy_tap_path" ]; then
          echo >&2 "unexpected non-directory at $legacy_tap_path"
          exit 1
        fi

        if [ -L "$navigator_pin_path" ]; then
          sudo \
            --user=${lib.escapeShellArg config.homebrew.user} \
            --set-home \
            ${config.homebrew.prefix}/bin/brew unpin --cask ${lib.escapeShellArg navigatorCaskToken}
        fi
      '')
      (lib.mkIf cfg.printing.enable ''
        stable_cask_receipt=${lib.escapeShellArg "${config.homebrew.prefix}/Caskroom/${orcaSlicerBaseCask}"}
        configured_cask_receipt=${lib.escapeShellArg "${config.homebrew.prefix}/Caskroom/${orcaSlicerCask}"}

        if [ -e "$stable_cask_receipt" ] || [ -L "$stable_cask_receipt" ]; then
          sudo \
            --user=${lib.escapeShellArg config.homebrew.user} \
            --set-home \
            ${config.homebrew.prefix}/bin/brew uninstall --cask ${lib.escapeShellArg orcaSlicerBaseCask} >/dev/null 2>&1 || true
        fi

        if [ ! -e /Applications/OrcaSlicer.app ] \
          && { [ -e "$configured_cask_receipt" ] || [ -L "$configured_cask_receipt" ]; }; then
          sudo \
            --user=${lib.escapeShellArg config.homebrew.user} \
            --set-home \
            ${config.homebrew.prefix}/bin/brew uninstall --cask ${lib.escapeShellArg orcaSlicerCask} >/dev/null 2>&1 || true
        fi
      '')
    ];
  };
}
