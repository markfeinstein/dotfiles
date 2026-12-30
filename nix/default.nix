{
  self,
  nixpkgs,
  nix-darwin,
  home-manager,
  nix-homebrew,
  nix-packages,
  brew-src,
  neovim-nightly-overlay,
  obsidian-nvim,
  rex-picker,
  yabai,
  pie,
  pi-subagents,
  ...
}:
let
  inherit (nixpkgs) lib;

  systems = [
    "aarch64-darwin"
    "aarch64-linux"
    "x86_64-linux"
  ];

  neovimNightlyFor = system: neovim-nightly-overlay.packages.${system}.default;
  packageOverlay = import ./overlays {
    obsidianNvimSrc = obsidian-nvim;
    nixPackages = nix-packages;
  };
  rexPickerOverlay = final: _prev: {
    rex-picker = rex-picker.packages.${final.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        ./patches/rex-picker-history-run-hint.patch
        ./patches/rex-picker-ui.patch
      ];
      # Newer Cargo hooks disable bundled SQLite; the pinned flake omits these inputs.
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ final.pkg-config ];
      buildInputs = (old.buildInputs or [ ]) ++ [ final.sqlite ];
      # Use Nix's SQLite consistently, including with older Cargo hooks.
      env = (old.env or { }) // {
        LIBSQLITE3_SYS_USE_PKG_CONFIG = "1";
      };
    });
  };
  yabaiOverlay = final: _prev: {
    yabai = yabai.packages.${final.stdenv.hostPlatform.system}.default;
  };
  pieOverlay = final: _prev: {
    pie-extensions =
      final.runCommand "pie-extensions"
        {
          nativeBuildInputs = [ final.nodejs ];
        }
        ''
          cd "${pie}"
          node scripts/build-local-package.mjs "$out"
        '';
  };
  piSubagentsOverlay = final: _prev: {
    pi-subagents = final.callPackage ./packages/pi-subagents.nix {
      src = pi-subagents;
      rev = pi-subagents.rev or "unknown";
    };
  };
  overlay = lib.composeManyExtensions [
    rexPickerOverlay
    yabaiOverlay
    pieOverlay
    piSubagentsOverlay
    packageOverlay
  ];
  nixpkgsConfig.allowUnfreePredicate =
    package:
    builtins.elem (lib.getName package) [
      "1password-cli"
      "antigravity-cli"
      "chatgpt"
      "keymapp"
      "copilot-language-server"
      "terraform"
    ];
  pkgsFor =
    system:
    import nixpkgs {
      inherit system;
      config = nixpkgsConfig;
      overlays = [ overlay ];
    };

  homeCommon.imports = [ ./modules/home ];
  homePersonal = {
    imports = [
      homeCommon
      ./profiles/personal.nix
      ./modules/home/ai
    ];
  };
  homeWork = {
    imports = [
      homeCommon
      ./profiles/work.nix
    ];
  };
  homeProfiles = {
    personal = homePersonal;
    work = homeWork;
  };

  darwinFoundation = {
    _module.args.yabaiInput = yabai;
    home-manager.extraSpecialArgs = {
      neovimNightly = neovimNightlyFor "aarch64-darwin";
    };

    imports = [
      ./modules/darwin
      ./modules/profile.nix
      home-manager.darwinModules.home-manager
      nix-homebrew.darwinModules.nix-homebrew
      (
        {
          config,
          lib,
          pkgs,
          ...
        }:
        {
          nix-homebrew = {
            enable = true;
            user = config.system.primaryUser;
            autoMigrate = true;
            extraEnv = {
              # The Nix-managed repository has no Git revisions. Homebrew 5
              # requires commit-shaped placeholders for its update report.
              HOMEBREW_UPDATE_BEFORE = "0000000000000000000000000000000000000000";
              HOMEBREW_UPDATE_AFTER = "0000000000000000000000000000000000000000";
            };
            # The Homebrew launcher filters nix-darwin's mas from Bundle's PATH.
            package = pkgs.applyPatches {
              name = "brew-bundle-mas";
              src = brew-src;
              patches = [
                (pkgs.replaceVars ./patches/homebrew-bundle-mas.patch {
                  mas = lib.getExe pkgs.mas;
                })
              ];
            };
          };
        }
      )
    ];
    nixpkgs = {
      hostPlatform = "aarch64-darwin";
      config = nixpkgsConfig;
      overlays = [ overlay ];
    };
  };

  mkDarwinProfile = profileName: homeModule: { config, ... }: {
    imports = [ darwinFoundation ];
    profile.name = profileName;
    home-manager.users.${config.profile.user.username}.imports = [ homeModule ];
  };

  darwinPersonal = mkDarwinProfile "personal" homePersonal;
  darwinWork = {
    imports = [ (mkDarwinProfile "work" homeWork) ];
    dotfiles = {
      openlogi.enable = true;
      rex.tailnetEnable = true;
    };
  };

  mkHome =
    system: profileModule:
    home-manager.lib.homeManagerConfiguration {
      pkgs = pkgsFor system;
      extraSpecialArgs = {
        neovimNightly = neovimNightlyFor system;
      };
      modules = [ profileModule ];
    };

  mkDarwin =
    modules:
    nix-darwin.lib.darwinSystem {
      modules = modules ++ [
        (_: {
          system.configurationRevision = self.rev or self.dirtyRev or null;
        })
      ];
    };

  homeConfigurations = builtins.listToAttrs (
    lib.concatMap (
      system:
      lib.mapAttrsToList (profileName: profileModule: {
        name = "${system}-${profileName}";
        value = mkHome system profileModule;
      }) homeProfiles
    ) systems
  );
  darwinConfigurations = {
    personal = mkDarwin [ darwinPersonal ];
    m5 = mkDarwin [
      darwinPersonal
      (
        { config, ... }:
        {
          dotfiles.yabai.installSource = "local";
          dotfiles.yabai.activeWindowHighlight = false;
          dotfiles.yabai.inactiveWindowDim = 0.5;
          dotfiles.yabai.inactiveWindowOpacity = 0.8;
          dotfiles.yabai.focusFollowsMouse = "autofocus";
          home-manager.users.${config.system.primaryUser} =
            { config, ... }:
            {
              programs.yabai = {
                install.localSigning = {
                  bundleIdentifier = "com.markfeinstein.yabai.local-development";
                  identity = "Developer ID Application: FeinSoftware (GYXXG6S7KM)";
                  teamIdentifier = "GYXXG6S7KM";
                };
                service.executable = "${config.home.homeDirectory}/Applications/Home Manager Apps/Yabai.app/Contents/MacOS/yabai";
              };
            };
        }
      )
    ];
    work = mkDarwin [ darwinWork ];
  };
  personalPkgs = darwinConfigurations.personal.pkgs;
  personalConfig = darwinConfigurations.personal.config;
  personalYabaiPackage =
    personalConfig.home-manager.users.${personalConfig.system.primaryUser}.programs.yabai.finalPackage;
  checks =
    lib.recursiveUpdate
      (lib.genAttrs systems (
        system:
        let
          pkgs = pkgsFor system;
          obsidianEnabledHome = homeConfigurations."${system}-work".extendModules {
            modules = [
              {
                profile.obsidian.vaults = lib.mkForce [
                  {
                    name = "alpha";
                    path = "~/vaults/alpha";
                  }
                  {
                    name = "beta";
                    path = "~/vaults/alpha-other";
                  }
                ];
                dotfiles.neovim.obsidian = {
                  dailyNotes = {
                    folder = "Journal";
                    dateFormat = "%Y/%m/%Y-%m-%d-%A";
                  };
                  templates.folder = "Templates";
                  notesSubdir = "Inbox";
                  capture = {
                    enable = true;
                    questionsFolder = "Knowledge/Questions";
                    questionTemplate = "Question.md";
                    logHeading = "## Activity";
                  };
                  references = {
                    enable = true;
                    peopleFolder = "Notes/People";
                  };
                  autosave.enable = false;
                };
              }
            ];
          };
          obsidianDisabledHome = homeConfigurations."${system}-personal".extendModules {
            modules = [
              {
                dotfiles.neovim.obsidian = {
                  capture = {
                    enable = false;
                    questionsFolder = "Questions";
                  };
                  references = {
                    enable = false;
                    peopleFolder = "People";
                  };
                };
              }
            ];
          };
          obsidianNoWorkspaceHome = homeConfigurations."${system}-work".extendModules {
            modules = [
              {
                profile.obsidian.vaults = lib.mkForce [ ];
                dotfiles.neovim.obsidian = {
                  capture.enable = true;
                  references.enable = true;
                  periodic.enable = true;
                };
              }
            ];
          };
        in
        {
          home-personal = homeConfigurations."${system}-personal".activationPackage;
          home-work = homeConfigurations."${system}-work".activationPackage;
          profile-obsidian = import ./tests/profile-obsidian.nix {
            inherit
              darwinConfigurations
              homeConfigurations
              lib
              pkgs
              system
              ;
          };
          rex-lua = pkgs.runCommand "rex-lua-check" { nativeBuildInputs = [ pkgs.lua5_1 ]; } ''
            ln -s ${../rex} rex
            for test in ${../tests/rex}/*.lua; do
              echo "Running $(basename "$test")"
              lua "$test"
            done
            touch "$out"
          '';
          rex-rebuild =
            pkgs.runCommand "rex-rebuild-check"
              {
                nativeBuildInputs = [
                  pkgs.gawk
                  pkgs.jq
                  pkgs.python3
                ];
              }
              ''
                export PATH="${pkgs.bashNonInteractive}/bin:$PATH"
                python ${./tests/rex-rebuild.py} ${../bin/rex/rebuild}
                touch "$out"
              '';
          obsidian-quickadd =
            pkgs.runCommand "obsidian-quickadd-check" { nativeBuildInputs = [ pkgs.nodejs ]; }
              ''
                QUESTION_SCRIPT=${../obsidian/quickadd/new-question.js} \
                DOTFILES_OBSIDIAN_LOG_CASES=${./tests/question-log-cases.json} \
                  node --test ${./tests/new-question.test.cjs}
                touch "$out"
              '';
          git-readonly =
            pkgs.runCommand "git-readonly-check"
              {
                nativeBuildInputs = [
                  pkgs.git
                  pkgs.python3
                ];
              }
              ''
                python ${./tests/git-readonly.py} ${../bin/git-readonly.py}
                touch "$out"
              '';
          import-gh-nix-token =
            let
              importer = lib.findFirst (
                package: lib.getName package == "import-gh-nix-token"
              ) null homeConfigurations."${system}-personal".config.home.packages;
            in
            assert importer != null;
            pkgs.runCommand "import-gh-nix-token-check" { } ''
              ${pkgs.stdenv.shell} ${./tests/import-gh-nix-token.sh} ${lib.getExe importer} ${./lib/init-pass.sh}
              touch "$out"
            '';
          ssh-key-sync = import ./tests/ssh-key-sync.nix {
            inherit
              darwinConfigurations
              homeConfigurations
              system
              lib
              pkgs
              ;
          };
          rebuild-source =
            let
              inlineShellLibrary = import ./lib/inline-shell-library.nix { inherit lib; };
              script = pkgs.writeText "rebuild" (inlineShellLibrary ../bin/rebuild ../bin/lib/profile.sh);
            in
            pkgs.runCommand "rebuild-source-check" { nativeBuildInputs = [ pkgs.git ]; } ''
              ${pkgs.stdenv.shell} ${./tests/rebuild-release-inputs.sh} ${script}
              ${pkgs.stdenv.shell} ${./tests/rebuild-ssh-sync.sh} ${script}
              touch "$out"
            '';
          marksman-binary = pkgs.runCommand "marksman-binary-check" { } ''
            ${pkgs.python3}/bin/python ${./tests/marksman-lsp.py} ${lib.getExe pkgs.marksman}
            touch "$out"
          '';
          obsidian-capture = pkgs.runCommand "obsidian-capture-check" { } ''
            run_profile_state() {
              state="$1"
              config="$2"
              pack="$3"
              profile_home="$TMPDIR/$state/home"
              export HOME="$profile_home"
              export XDG_CONFIG_HOME="$profile_home/.config"
              export XDG_DATA_HOME="$profile_home/.local/share"
              export XDG_STATE_HOME="$profile_home/.local/state"
              export XDG_CACHE_HOME="$profile_home/.cache"
              mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/nvim/site/pack"
              ln -s "$config" "$XDG_CONFIG_HOME/nvim"
              ln -s "$pack" "$XDG_DATA_HOME/nvim/site/pack/hm"
              DOTFILES_OBSIDIAN_EXPECT_STATE="$state" \
                ${lib.getExe homeConfigurations."${system}-personal".config.programs.neovim.finalPackage} \
                --headless -i NONE -n -c 'lua dofile("${./tests/obsidian-profile-state-test.lua}")'
            }

            run_profile_state \
              disabled \
              ${obsidianDisabledHome.config.dotfiles.neovim.finalConfigSource} \
              ${obsidianDisabledHome.config.xdg.dataFile."nvim/site/pack/hm".source}
            run_profile_state \
              no-workspace \
              ${obsidianNoWorkspaceHome.config.dotfiles.neovim.finalConfigSource} \
              ${obsidianNoWorkspaceHome.config.xdg.dataFile."nvim/site/pack/hm".source}

            export HOME="$TMPDIR/enabled/home"
            export XDG_CONFIG_HOME="$HOME/.config"
            export XDG_DATA_HOME="$HOME/.local/share"
            export XDG_STATE_HOME="$HOME/.local/state"
            export XDG_CACHE_HOME="$HOME/.cache"
            mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/nvim/site/pack"
            ln -s ${obsidianEnabledHome.config.dotfiles.neovim.finalConfigSource} "$XDG_CONFIG_HOME/nvim"
            ln -s ${
              obsidianEnabledHome.config.xdg.dataFile."nvim/site/pack/hm".source
            } "$XDG_DATA_HOME/nvim/site/pack/hm"
            DOTFILES_OBSIDIAN_LOG_CASES=${./tests/question-log-cases.json} \
              ${lib.getExe obsidianEnabledHome.config.programs.neovim.finalPackage} \
              --headless -i NONE -n -c 'lua dofile("${./tests/obsidian-capture-test.lua}")'
            touch "$out"
          '';
          obsidian-periodic =
            let
              home = homeConfigurations."${system}-work".extendModules {
                modules = [
                  {
                    profile.obsidian.vaults = lib.mkForce [
                      {
                        name = "first";
                        path = "~/vaults/first";
                      }
                      {
                        name = "second";
                        path = "~/vaults/second";
                      }
                    ];
                    dotfiles.neovim.obsidian = {
                      periodic.enable = true;
                      autosave.enable = false;
                    };
                  }
                ];
              };
            in
            # The default must stay identical to the desktop plugin's data.json.
            assert lib.assertMsg (
              home.config.dotfiles.neovim.obsidian.periodic.settings
              == lib.importJSON ./tests/periodic-notes-desktop.json
            ) "default periodic settings differ from the desktop data.json";
            pkgs.runCommand "obsidian-periodic-check" { } ''
              # Vault roots must be canonical, so resolve any symlinked TMPDIR.
              export HOME="$(cd "$TMPDIR" && pwd -P)/home"
              export XDG_CONFIG_HOME="$HOME/.config"
              export XDG_DATA_HOME="$HOME/.local/share"
              export XDG_STATE_HOME="$HOME/.local/state"
              export XDG_CACHE_HOME="$HOME/.cache"
              mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/nvim/site/pack" "$HOME/vaults/first" "$HOME/vaults/second"
              ln -s ${home.config.dotfiles.neovim.finalConfigSource} "$XDG_CONFIG_HOME/nvim"
              ln -s ${home.config.xdg.dataFile."nvim/site/pack/hm".source} "$XDG_DATA_HOME/nvim/site/pack/hm"
              cd "$TMPDIR"
              ${lib.getExe home.config.programs.neovim.finalPackage} \
                --headless -i NONE -n -c 'lua dofile("${./tests/obsidian-periodic-test.lua}")'
              touch "$out"
            '';
          obsidian-bases =
            let
              home = obsidianEnabledHome.extendModules {
                modules = [ { dotfiles.neovim.tooling.web.enable = false; } ];
              };
            in
            assert toString pkgs.vimPlugins.obsidian-nvim.src == toString obsidian-nvim;
            pkgs.runCommand "obsidian-bases-check" { } ''
              export HOME="$TMPDIR/home"
              export XDG_CONFIG_HOME="$HOME/.config"
              export XDG_DATA_HOME="$HOME/.local/share"
              export XDG_STATE_HOME="$HOME/.local/state"
              export XDG_CACHE_HOME="$HOME/.cache"
              mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/nvim/site/pack"
              ln -s ${home.config.dotfiles.neovim.finalConfigSource} "$XDG_CONFIG_HOME/nvim"
              ln -s ${home.config.xdg.dataFile."nvim/site/pack/hm".source} "$XDG_DATA_HOME/nvim/site/pack/hm"
              ${lib.getExe home.config.programs.neovim.finalPackage} \
                --headless -i NONE -n -c 'lua dofile("${./tests/obsidian-bases-test.lua}")'
              touch "$out"
            '';
          neovim-cached-plugins =
            let
              home = homeConfigurations."${system}-personal".extendModules {
                modules = [ { dotfiles.neovim.extraLuaConfig = "vim.g.dotfiles_override_loaded = true"; } ];
              };
              upstreamPkgs = import nixpkgs {
                inherit system;
                config = nixpkgsConfig;
              };
              grammarNames = pkgs.writeText "neovim-test-grammars.json" (
                builtins.toJSON home.config.dotfiles.neovim.treesitterGrammars
              );
            in
            assert lib.all (name: pkgs.vimPlugins.${name}.drvPath == upstreamPkgs.vimPlugins.${name}.drvPath) [
              "flash-nvim"
              "blink-cmp"
              "codediff-nvim"
              "nvim-treesitter"
            ];
            pkgs.runCommand "neovim-cached-plugins-check" { } ''
              export HOME="$TMPDIR/home"
              export XDG_CONFIG_HOME="$HOME/.config"
              export XDG_DATA_HOME="$HOME/.local/share"
              export XDG_STATE_HOME="$HOME/.local/state"
              export XDG_CACHE_HOME="$HOME/.cache"
              export SHELL=${lib.getExe pkgs.nushell}
              export DOTFILES_TEST_GRAMMARS=${grammarNames}
              unset REX_SESSION
              export REX_BLOCK=fixture-block
              mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/nvim/site/pack"
              ln -s ${home.config.dotfiles.neovim.finalConfigSource} "$XDG_CONFIG_HOME/nvim"
              ln -s ${home.config.xdg.dataFile."nvim/site/pack/hm".source} "$XDG_DATA_HOME/nvim/site/pack/hm"
              ${lib.getExe home.config.programs.neovim.finalPackage} --headless -i NONE \
                -c 'lua dofile("${./tests/neovim-cached-plugins.lua}")'
              touch "$out"
            '';
          neovim-cache-namespace =
            let
              home = homeConfigurations."${system}-personal";
            in
            pkgs.runCommand "neovim-cache-namespace-check" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
              export HOME="$TMPDIR/home"
              mkdir -p "$HOME"
              DOTFILES_NVIM=${lib.getExe home.config.programs.neovim.finalPackage} \
                DOTFILES_NVIM_CONFIG=${home.config.dotfiles.neovim.finalConfigSource} \
                DOTFILES_NVIM_PACK=${home.config.xdg.dataFile."nvim/site/pack/hm".source} \
                node --test ${./tests/neovim-cache-namespace.test.cjs}
              touch "$out"
            '';
        }
      ))
      {
        aarch64-darwin = {
          darwin-personal = darwinConfigurations.personal.config.system.build.toplevel;
          darwin-work = darwinConfigurations.work.config.system.build.toplevel;
          homebrew-mas = personalPkgs.runCommand "homebrew-mas-check" { } ''
            ${personalPkgs.bash}/bin/bash ${./tests/homebrew-mas.sh} ${./patches/homebrew-bundle-mas.patch}
            touch $out
          '';
          darwin-sudo-biometric-fallback =
            let
              sudoLocal = mac: mac.config.environment.etc."pam.d/sudo_local".source;
              defaultPolicies = map sudoLocal (builtins.attrValues darwinConfigurations);
              untimed = darwinConfigurations.work.extendModules {
                modules = [ { dotfiles.sudo.biometricTimeoutSeconds = null; } ];
              };
            in
            personalPkgs.runCommand "sudo-biometric-fallback-check" { } ''
              rules() { awk 'NF && $1 !~ /^#/ { $1=$1; print }' "$1"; }
              for policy in ${lib.escapeShellArgs defaultPolicies}; do
                diff -u <(echo "auth sufficient ${personalPkgs.pam-tid-look}/lib/pam/pam_tid_look.so timeout=30") \
                  <(rules "$policy")
              done
              diff -u <(echo 'auth sufficient pam_tid.so') <(rules ${sudoLocal untimed})
              touch "$out"
            '';
          yabai-local-source =
            let
              m5 = darwinConfigurations.m5.config;
              # Keep the opt-in local source restricted to Git checkouts.
              select =
                sourceInfo:
                let
                  mac = darwinConfigurations.m5.extendModules {
                    modules = [
                      {
                        _module.args.yabaiInput = lib.mkForce (yabai // { inherit sourceInfo; });
                      }
                    ];
                  };
                in
                mac.config.home-manager.users.${mac.config.system.primaryUser}.programs.yabai;
              archive = select (removeAttrs yabai.sourceInfo [ "revCount" ]);
              checkout = select (yabai.sourceInfo // { revCount = 1; });
              head = yabai.packages.aarch64-darwin.head;
            in
            assert m5.dotfiles.yabai.installSource == "local";
            assert !checkout.settings.config.active_window_highlight;
            assert checkout.settings.config.inactive_window_dim == 0.5;
            assert m5.dotfiles.yabai.inactiveWindowOpacity == 0.8;
            assert checkout.settings.config.focus_follows_mouse == "autofocus";
            assert !(builtins.tryEval archive.install.source).success;
            assert checkout.install.source == "head";
            assert checkout.finalPackage == head;
            assert
              !((builtins.fromJSON personalConfig.dotfiles.yabai.nativeConfigJson).config ? inactive_window_dim);
            assert
              !(
                (builtins.fromJSON personalConfig.dotfiles.yabai.nativeConfigJson).config ? inactive_window_opacity
              );
            assert checkout.install.localSigning.teamIdentifier == "GYXXG6S7KM";
            assert lib.hasSuffix "/Applications/Home Manager Apps/Yabai.app/Contents/MacOS/yabai"
              checkout.service.finalExecutable;
            personalPkgs.runCommand "yabai-local-source-check" { } "touch $out";
          yabai-signed-app = personalPkgs.runCommand "yabai-signed-app-check" { } ''
            app=${personalYabaiPackage}/Applications/Yabai.app
            executable="$app/Contents/MacOS/yabai"

            test -x "$executable"
            /usr/bin/lipo "$executable" -verify_arch arm64
            test "$(/usr/bin/lipo -archs "$executable")" = arm64
            test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" = \
              com.markfeinstein.yabai
            /usr/bin/codesign --verify --deep --strict "$app"
            /usr/bin/codesign -dv --verbose=4 "$app" 2>&1 \
              | ${personalPkgs.gnugrep}/bin/grep -Fx 'TeamIdentifier=GYXXG6S7KM'
            touch "$out"
          '';
        };
      };
in
{
  overlays.default = overlay;

  packages = lib.genAttrs systems (
    system:
    let
      pkgs = pkgsFor system;
    in
    {
      inherit (pkgs)
        git-project
        git-readonly
        marksman
        pie-extensions
        ;
    }
  );

  homeModules = {
    common = homeCommon;
    personal = homePersonal;
    work = homeWork;
  };

  darwinModules = {
    common = darwinFoundation;
    personal = darwinPersonal;
    work = darwinWork;
  };

  inherit checks darwinConfigurations homeConfigurations;

  formatter = lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
}
