{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.rebuild;
  inlineShellLibrary = import ../../lib/inline-shell-library.nix { inherit lib; };
  script = inlineShellLibrary ../../../bin/rebuild ../../../bin/lib/profile.sh;
  # An exported DOTFILES_COMMIT_MODEL still wins over the profile's choice.
  commitModelDefault = lib.optionalString (cfg.commitModel != null) ''
    if [[ -z "''${DOTFILES_COMMIT_MODEL+x}" ]]; then
      DOTFILES_COMMIT_MODEL=${lib.escapeShellArg cfg.commitModel}
    fi
  '';
  githubTokenReferenceDefault = lib.optionalString (cfg.githubTokenReference != null) ''
    if [[ -z "''${DOTFILES_NIX_GITHUB_TOKEN_REFERENCE+x}" ]]; then
      DOTFILES_NIX_GITHUB_TOKEN_REFERENCE=${lib.escapeShellArg cfg.githubTokenReference}
    fi
  '';
  rebuild = pkgs.writeShellApplication {
    name = "rebuild";
    # Use the installed Nix client so Determinate-specific settings remain valid.
    runtimeInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.findutils
      pkgs.git
      pkgs.gnugrep
      pkgs.gnused
    ]
    ++ lib.optionals config.dotfiles.credentials.enable [
      config.programs.gh.package
      pkgs.pass
      (import ../../lib/init-pass.nix { inherit config lib pkgs; })
    ];
    text = commitModelDefault + githubTokenReferenceDefault + script;
  };
in
{
  options.dotfiles.rebuild = {
    commitModel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "openai/gpt-6.2-astra";
      description = ''
        Pi model that writes rebuild commit subjects. Pi runs without
        extensions for this, so pick a model this account can use without them;
        null keeps Pi's own default.
      '';
    };

    githubTokenReference = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "op://.+");
      default = null;
      example = "op://Private/Nix GitHub API token/password";
      description = ''
        Non-secret 1Password reference for a GitHub API token used only by
        flake updates when neither a saved gh login nor a pass entry is used.
      '';
    };
  };

  config.home.packages = [ rebuild ];
}
