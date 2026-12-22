{
  self,
  nixpkgs,
  nix-darwin,
  home-manager,
  nix-homebrew,
  brew-src,
  neovim-nightly-overlay,
  obsidian-nvim,
  rex-picker,
  yabai,
  pi-subagents,
  pi-bolt-nix,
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
  packageOverlay = import ./overlays { obsidianNvimSrc = obsidian-nvim; };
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
  piSubagentsOverlay = final: _prev: {
    pi-subagents = final.callPackage ./packages/pi-subagents.nix {
      src = pi-subagents;
      rev = pi-subagents.rev or "unknown";
    };
  };
  piBoltOverlay =
    final: _prev:
    let
      platform = if final.stdenv.hostPlatform.isDarwin then "darwin" else "linux";
      variant = if final.stdenv.hostPlatform.isx86_64 then "x64-baseline" else "arm64";
      hashes = {
        "aarch64-darwin" = "sha256-fI7t4nuZAKqsfEzjlKVxcobVUPqeGF36E8YRlu+OlLY=";
        "aarch64-linux" = "sha256-2l/8qwCGuIFXy6mzioPv9D6eqyk7+q6NbPq9K6EXc8k=";
        "x86_64-linux" = "sha256-wCg5kIRK6o8K6W2VqM4HJ613Aq1Wex5cqOZ/5qtTF6A=";
      };
    in
    {
      # The upstream flake currently prefixes its version twice in the release
      # URL; keep its derivation and fix only the source URL and hash here.
      pi-bolt = pi-bolt-nix.packages.${final.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
        src = final.fetchurl {
          url = "https://github.com/opensec-git/Pi-Bolt/releases/download/${old.version}/pi-bolt-${platform}-${variant}.tar.gz";
          hash = hashes.${final.stdenv.hostPlatform.system};
        };
        # On macOS, the small `pi` launcher starts the adjacent native
        # `pi-bin`; the upstream Nix package installs only the launcher.
        postInstall = (old.postInstall or "") + ''
          install -m755 pi-bin "$out/libexec/pi-bin"
        '';
      });
    };
  overlay = lib.composeManyExtensions [
    rexPickerOverlay
    yabaiOverlay
    piSubagentsOverlay
    piBoltOverlay
    packageOverlay
  ];
  nixpkgsConfig.allowUnfreePredicate =
    package:
    builtins.elem (lib.getName package) [
      "1password-cli"
      "keymapp"
      "claude-code"
      "copilot-language-server"
      "crush"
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
          dotfiles.yabai.installSource = "head";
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
          github-https = import ./tests/github-https.nix {
            personal = homeConfigurations."${system}-personal".config;
            work = homeConfigurations."${system}-work".config;
            inherit lib pkgs;
          };
          opencode-v2 = import ./tests/opencode-v2.nix {
            personal = homeConfigurations."${system}-personal";
            work = homeConfigurations."${system}-work";
            inherit lib pkgs;
          };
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
          # Rex owns its agent skill: neither profile's Home Manager installs
          # one, and both Darwin activations run the skill setup script. Rex is
          # Darwin-only, so Linux homes have no Rex activation to check.
          rex-skill-setup =
            let
              homes = map (profile: homeConfigurations."${system}-${profile}".config) [
                "personal"
                "work"
              ];
            in
            assert lib.all (home: !(builtins.hasAttr ".agents/skills/rex/SKILL.md" home.home.file)) homes;
            assert lib.all (
              home: lib.hasInfix "-skill-setup \"$rex\"" home.home.activation.manageRexClient.data
            ) (lib.optionals pkgs.stdenv.hostPlatform.isDarwin homes);
            pkgs.runCommand "rex-skill-setup-check"
              {
                nativeBuildInputs = [
                  pkgs.coreutils
                  pkgs.jq
                  pkgs.python3
                ];
              }
              ''
                export PATH="${pkgs.bashNonInteractive}/bin:$PATH"
                python ${./tests/rex-skill-setup.py} ${../bin/rex/skill-setup}
                touch "$out"
              '';
          rex-worker-labels =
            pkgs.runCommand "rex-worker-labels-check"
              {
                nativeBuildInputs = [
                  pkgs.coreutils
                  pkgs.gawk
                  pkgs.jq
                  pkgs.python3
                ];
              }
              ''
                export PATH="${pkgs.bashNonInteractive}/bin:$PATH"
                python ${./tests/rex-label-window.py} ${../.}
                touch "$out"
              '';
          pi-hash-edit =
            pkgs.runCommand "pi-hash-edit-check"
              {
                nativeBuildInputs = [
                  pkgs.coreutils
                  pkgs.nodejs
                ];
              }
              ''
                cp ${../agents/extensions/hash-edit.ts} hash-edit.ts
                cp ${../agents/extensions/hash-edit.test.ts} hash-edit.test.ts
                node --test hash-edit.test.ts
                touch "$out"
              '';
          pi-compaction =
            let
              piPackages = home: home.config.programs.pi-coding-agent.settings.packages;
              groundedPackage =
                home:
                let
                  matches = lib.filter (lib.hasInfix "-pi-grounded-compaction-") (piPackages home);
                in
                assert builtins.length matches == 1;
                builtins.head matches;
              # Old Sol-only compaction extensions would race grounded-compaction.
              noOtherCompactor =
                home:
                lib.all (name: !(lib.hasSuffix "-compaction" name)) (
                  map (lib.removePrefix ".pi/agent/extensions/") (builtins.attrNames home.config.home.file)
                );
              personalHome = homeConfigurations."${system}-personal";
              workHome = homeConfigurations."${system}-work";
              bridgeWorkHome = workHome.extendModules {
                modules = [ { dotfiles.pi.claudeBridge.enable = true; } ];
              };
            in
            assert lib.all noOtherCompactor [
              personalHome
              workHome
              bridgeWorkHome
            ];
            pkgs.runCommand "pi-compaction-check"
              {
                nativeBuildInputs = [ pkgs.nodejs ];
                PI_BIN = lib.getExe pkgs.pi-coding-agent;
                PI_MODULE_ROOT = "${pkgs.pi-coding-agent}/lib/node_modules/pi-monorepo";
                PI_COMPACTION_SETTINGS = pkgs.writeText "pi-compaction-settings.json" (
                  builtins.toJSON (import ./modules/home/pi/settings.nix { inherit lib pkgs; }).compaction
                );
                PI_GROUNDED_PERSONAL = groundedPackage personalHome;
                PI_GROUNDED_WORK = groundedPackage workHome;
                PI_GROUNDED_WORK_BRIDGE = groundedPackage bridgeWorkHome;
              }
              ''
                export HOME="$TMPDIR/home"
                mkdir -p "$HOME"
                node --test \
                  ${./tests/pi-compaction.test.mjs} \
                  ${./tests/pi-grounded-compaction.test.mjs}
                touch "$out"
              '';
          pi-coordinator = import ./tests/pi-coordinator.nix {
            home = homeConfigurations."${system}-work";
            inherit lib pkgs;
          };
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
          code-review-helper =
            pkgs.runCommand "code-review-helper-check"
              {
                nativeBuildInputs = [
                  pkgs.git
                  pkgs.git-readonly
                  pkgs.nodejs
                ];
              }
              ''
                export HOME="$TMPDIR/home"
                mkdir -p "$HOME"
                # The installed copy: the helper finds policy.json beside it.
                CODE_REVIEW_HELPER=${
                  homeConfigurations."${system}-personal".activationPackage
                }/home-files/.agents/skills/code-review/scripts/review.mjs \
                  node --test ${./tests/code-review.test.cjs}
                touch "$out"
              '';
          guardrails-rules =
            pkgs.runCommand "guardrails-rules-check" { nativeBuildInputs = [ pkgs.nodejs ]; }
              ''
                GUARDRAILS_RULES=${
                  pkgs.writeText "guardrails.json" (builtins.toJSON (import ./modules/home/pi/guardrails.nix { }))
                } \
                GUARDRAILS_RULES_INFRA=${
                  pkgs.writeText "guardrails-infra.json" (
                    builtins.toJSON (import ./modules/home/pi/guardrails.nix { gateInfraChanges = true; })
                  )
                } \
                  node --test ${./tests/guardrails-rules.test.cjs}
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
          rebuild-source =
            let
              inlineShellLibrary = import ./lib/inline-shell-library.nix { inherit lib; };
              script = pkgs.writeText "rebuild" (inlineShellLibrary ../bin/rebuild ../bin/lib/profile.sh);
              rebuildPackage = lib.findFirst (
                package: lib.getName package == "rebuild"
              ) null homeConfigurations."${system}-personal".config.home.packages;
            in
            assert rebuildPackage != null;
            pkgs.runCommand "rebuild-source-check" { nativeBuildInputs = [ pkgs.git ]; } ''
              ${pkgs.stdenv.shell} ${./tests/rebuild-source.sh} ${script} ${lib.getExe rebuildPackage}
              ${pkgs.stdenv.shell} ${./tests/rebuild-release-inputs.sh} ${script}
              touch "$out"
            '';
          pi-profile-options = import ./tests/pi-profile-options.nix {
            home = homeConfigurations."${system}-work";
            personal = homeConfigurations."${system}-personal";
            inherit lib pkgs;
          };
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
              github = m5.home-manager.users.${m5.system.primaryUser}.programs.yabai;
              # Keep the opt-in local source restricted to Git checkouts.
              select =
                sourceInfo:
                let
                  mac = darwinConfigurations.m5.extendModules {
                    modules = [
                      {
                        _module.args.yabaiInput = lib.mkForce (yabai // { inherit sourceInfo; });
                        dotfiles.yabai.installSource = lib.mkForce "local";
                      }
                    ];
                  };
                in
                mac.config.home-manager.users.${mac.config.system.primaryUser}.programs.yabai;
              archive = select (removeAttrs yabai.sourceInfo [ "revCount" ]);
              checkout = select (yabai.sourceInfo // { revCount = 1; });
              head = yabai.packages.aarch64-darwin.head;
            in
            assert m5.dotfiles.yabai.installSource == "head";
            assert github.install.source == "head";
            assert github.finalPackage == head;
            assert !github.settings.config.active_window_highlight;
            assert github.settings.config.inactive_window_dim == 0.5;
            assert m5.dotfiles.yabai.inactiveWindowOpacity == 0.8;
            assert github.settings.config.focus_follows_mouse == "autofocus";
            assert !(builtins.tryEval archive.install.source).success;
            assert checkout.install.source == "head";
            assert checkout.finalPackage == head;
            assert
              !((builtins.fromJSON personalConfig.dotfiles.yabai.nativeConfigJson).config ? inactive_window_dim);
            assert
              !(
                (builtins.fromJSON personalConfig.dotfiles.yabai.nativeConfigJson).config ? inactive_window_opacity
              );
            assert github.install.localSigning.teamIdentifier == "GYXXG6S7KM";
            assert lib.hasSuffix "/Applications/Home Manager Apps/Yabai.app/Contents/MacOS/yabai"
              github.service.finalExecutable;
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

  inherit
    checks
    darwinConfigurations
    homeConfigurations
    ;

  formatter = lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
}
