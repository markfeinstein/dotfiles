{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.ssh.onePasswordAgent;
  profileCfg = config.profile.ssh.onePasswordAgent;
  exportCfg = config.profile.ssh.onePasswordExport;
  exportEnabled = exportCfg.vaults != [ ];
  exportProfile = if config.profile.name == null then "default" else config.profile.name;
  exportKeys = pkgs.writeShellScript "onepassword-ssh-key-sync" ''
    exec ${lib.getExe pkgs.python3} ${../../../bin/ssh-key-sync.py} ${lib.escapeShellArg exportProfile} \
      ${lib.escapeShellArg (builtins.toJSON { inherit (exportCfg) vaults revision; })} \
      ${lib.getExe' pkgs._1password-cli "op"} ${lib.getExe' pkgs.openssh "ssh-keygen"} "$@"
  '';
  # A mapping cannot activate if its vault is opted out or its key has not
  # been exported yet. Only match the exact host and user, not the whole vault.
  exportedIdentities = lib.filter (
    identity: lib.elem identity.vault exportCfg.vaults
  ) exportCfg.identities;
  identityTargets = map (
    identity: "${lib.toLower identity.host}:${identity.user}"
  ) exportedIdentities;
  exportDir = ".ssh/onepassword-export/${exportProfile}/current";
  exportedKeyPresent = pkgs.writeShellScript "exported-ssh-key-present" ''
    key="$HOME/${exportDir}/$1"
    [[ -f "$key" && -r "$key" && -O "$key" && ! -L "$key" ]]
  '';
  exportIdentityConfig = pkgs.writeText "exported-ssh-identities.conf" (
    lib.concatMapStrings (identity: ''
      Match host ${identity.host} user ${identity.user} exec "${exportedKeyPresent} ${identity.vault}-${identity.item}"
        IdentityAgent none
        IdentitiesOnly yes
        IdentityFile ~/${exportDir}/${identity.vault}-${identity.item}
    '') exportedIdentities
    + "Match all\n"
  );

  darwinSocket = ''"~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"'';
  useRexAgent = cfg.enable && config.dotfiles.rex.enable && config.profile.name == "personal";
  # Include paths may contain spaces (for example, a local config under a
  # custom XDG directory). Quote for OpenSSH, not for the shell.
  quote = value: ''"${lib.replaceStrings [ "\\" "\"" ] [ "\\\\" "\\\"" ] value}"'';

  # Rex sets SSH_AUTH_SOCK even without a forward. Compare the actual sockets
  # so a local Rex terminal still uses 1Password, not macOS's default agent.
  rexAgentForwarded = pkgs.writeShellScript "rex-agent-forwarded" ''
    [[ -n "''${REX_BLOCK:-}" && -S "''${SSH_AUTH_SOCK:-}" ]] || exit 1
    rex=${lib.escapeShellArg config.dotfiles.rex.bundledCliPath}
    forwards=$("$rex" --autostart=false --timeout 1s forward ls -s "$REX_BLOCK" --json 2>/dev/null) || exit 1
    while IFS= read -r -d "" listener; do
      [[ "$SSH_AUTH_SOCK" -ef "$listener" ]] && exit 0
    done < <(${lib.getExe pkgs.jq} --raw-output0 '
      .forwards[]? | select(.state == "active" and .direction == "remote") | .listen
    ' <<< "$forwards")
    exit 1
  '';

  agentConfig = (pkgs.formats.toml { }).generate "1password-ssh-agent.toml" {
    "ssh-keys" = map (selector: lib.filterAttrs (_: value: value != null) selector) profileCfg.keys;
  };
in
{
  options.dotfiles.ssh.localIncludes = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Host-local SSH config files consulted before the default 1Password agent";
  };

  options.dotfiles.ssh.onePasswordAgent.enable = lib.mkOption {
    type = lib.types.bool;
    default = profileCfg.enable;
    description = "Whether to use the 1Password SSH agent socket on Darwin";
  };

  config = {
    assertions = [
      {
        assertion = !cfg.enable || pkgs.stdenv.hostPlatform.isDarwin;
        message = "dotfiles.ssh.onePasswordAgent.enable is only supported on Darwin";
      }
      {
        assertion = lib.length (lib.unique identityTargets) == lib.length identityTargets;
        message = "profile.ssh.onePasswordExport.identities must select at most one exported key per host and user";
      }
    ];

    xdg.configFile."1Password/ssh/agent.toml" = lib.mkIf (cfg.enable && profileCfg.keys != [ ]) {
      source = agentConfig;
    };

    # Install a stable entry point for rebuild to call after switching (outside sudo).
    home.file.".ssh/onepassword-export-sync" = lib.mkIf exportEnabled { source = exportKeys; };
    home.activation.syncSshKeys = lib.mkIf exportEnabled (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${exportKeys} --check
      ''
    );

    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
      includes =
        lib.optional (exportedIdentities != [ ]) (toString exportIdentityConfig)
        ++ map quote config.dotfiles.ssh.localIncludes
        ++ lib.optional cfg.enable "~/.ssh/1Password/config";

      # OpenSSH keeps the first IdentityAgent it reads. Host * is the fallback.
      settings.rex-agent = lib.mkIf useRexAgent {
        header = ''Match exec "${rexAgentForwarded}"'';
        IdentityAgent = "SSH_AUTH_SOCK";
      };

      settings."*" = {
        # Rex remote hosts need to use the selected agent for Git and SSH.
        ForwardAgent = true;
      }
      // lib.optionalAttrs (cfg.enable && pkgs.stdenv.hostPlatform.isDarwin) {
        IdentityAgent = darwinSocket;
      };
    };
  };
}
