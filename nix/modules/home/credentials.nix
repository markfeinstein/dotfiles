{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.credentials;
  importGhNixToken = pkgs.writeShellApplication {
    name = "import-gh-nix-token";
    runtimeInputs = [
      config.programs.gh.package
      pkgs.pass
      (import ../../lib/init-pass.nix { inherit config lib pkgs; })
    ];
    text = ''
      set +x
      if [[ $# -gt 1 || ( $# -eq 1 && ''${1-} != --replace ) ]]; then
        echo 'Usage: import-gh-nix-token [--replace]' >&2
        exit 2
      fi

      export PASSWORD_STORE_DIR
      PASSWORD_STORE_DIR=''${PASSWORD_STORE_DIR:-${lib.escapeShellArg cfg.passwordStoreDirectory}}
      entry=github/nix-api-token
      if [[ -e "$PASSWORD_STORE_DIR/$entry.gpg" && ''${1-} != --replace ]]; then
        echo "$entry already exists. Use --replace to update it." >&2
        exit 1
      fi

      # Only import the saved login, never an ambient CI or shell token.
      unset GH_TOKEN GITHUB_TOKEN GH_DEBUG token
      if ! token=$(gh auth token --hostname github.com 2>/dev/null) ||
         [[ -z "$token" || "$token" == *[[:space:]]* ]]; then
        echo 'Could not read the saved github.com login. Check gh auth status.' >&2
        exit 1
      fi
      if [[ ! -s "$PASSWORD_STORE_DIR/.gpg-id" && ! -s "$PASSWORD_STORE_DIR/github/.gpg-id" ]]; then
        dotfiles-init-pass || { echo 'Pass setup incomplete. Retry in an interactive terminal.' >&2; exit 1; }
      fi
      printf '%s\n' "$token" | pass insert --multiline --force "$entry" >/dev/null
      [[ -s "$PASSWORD_STORE_DIR/$entry.gpg" ]]
      echo "Saved the current github.com login to pass: $entry"
    '';
  };
  absolutePath =
    description:
    lib.mkOption {
      type = lib.types.str;
      inherit description;
    };
in
{
  options.dotfiles.credentials = {
    enable = lib.mkEnableOption "personal pass, GPG, and non-secret credential environment";

    passwordStoreDirectory = absolutePath "Directory containing the personal pass store" // {
      default = "${config.xdg.dataHome}/password-store";
    };

    localSshConfigPath = absolutePath "Optional machine-local OpenSSH include" // {
      default = "${config.home.homeDirectory}/.ssh/config.local";
    };

    sopsAgeKeyFile = absolutePath "Expected local SOPS age-key file" // {
      default = "${config.xdg.configHome}/sops/age/keys.txt";
    };

    biometricUnlock = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether the 1Password CLI may use biometric unlock integration";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.all (path: lib.hasPrefix "/" path) [
          cfg.passwordStoreDirectory
          cfg.localSshConfigPath
          cfg.sopsAgeKeyFile
        ];
        message = "dotfiles.credentials paths must be absolute";
      }
    ];

    dotfiles.ssh.localIncludes = [ cfg.localSshConfigPath ];

    home = {
      packages = [
        pkgs.gnupg
        pkgs.pass
        importGhNixToken
      ];

      sessionVariables = {
        PASSWORD_STORE_DIR = cfg.passwordStoreDirectory;
        SOPS_AGE_KEY_FILE = cfg.sopsAgeKeyFile;
      }
      // lib.optionalAttrs cfg.biometricUnlock {
        OP_BIOMETRIC_UNLOCK_ENABLED = "true";
      };

      activation.prepareCredentialPaths = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
        store=${lib.escapeShellArg cfg.passwordStoreDirectory}
        compatibility="$HOME/.password-store"

        if [ -L "$store" ] || { [ -e "$store" ] && [ ! -d "$store" ]; }; then
          echo "Refusing unsafe password store path: $store" >&2
          exit 1
        fi
        if [ -e "$store" ] && [ ! -O "$store" ]; then
          echo "Refusing password store not owned by the current user: $store" >&2
          exit 1
        fi
        if [ -e "$compatibility" ] && [ ! -L "$compatibility" ]; then
          echo "Refusing to replace existing non-symlink $compatibility" >&2
          exit 1
        fi

        $DRY_RUN_CMD install -d -m 0700 "$store"
      '';

      file.".password-store".source = config.lib.file.mkOutOfStoreSymlink cfg.passwordStoreDirectory;
    };
  };
}
