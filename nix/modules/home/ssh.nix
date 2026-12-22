{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.ssh.onePasswordAgent;
  profileCfg = config.profile.ssh.onePasswordAgent;
  darwinSocket = ''"~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"'';
  useRexAgent = cfg.enable && config.dotfiles.rex.enable && config.profile.name == "personal";
  sshHosts = import ../../lib/github-ssh-config.nix { inherit config lib pkgs; };
  personalMac = pkgs.stdenv.hostPlatform.isDarwin && config.profile.name == "personal";
  enroll = pkgs.writeShellApplication {
    name = "enroll-github-ssh";
    runtimeInputs = [
      pkgs.coreutils
      config.programs.gh.package
    ];
    text = builtins.readFile ../../lib/github-ssh.sh;
  };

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
    description = "Host-local SSH config files consulted before 1Password, except for enrolled GitHub connections";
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
    ];

    xdg.configFile."1Password/ssh/agent.toml" = lib.mkIf (cfg.enable && profileCfg.keys != [ ]) {
      source = agentConfig;
    };

    # Home Manager still owns ~/.ssh/config. Its target is the complete config
    # selected for this Mac after optional enrollment, not a host include.
    home.file.".ssh/config".source = lib.mkIf personalMac (
      lib.mkForce (config.lib.file.mkOutOfStoreSymlink sshHosts.path)
    );
    home.activation.githubSSH = lib.mkIf personalMac (
      lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" "migrateGhAccounts" ] ''
        if [[ -t 0 ]]; then
          run ${sshHosts.install} ${lib.escapeShellArg sshHosts.path} ${lib.getExe enroll}
        else
          run ${sshHosts.install} ${lib.escapeShellArg sshHosts.path}
        fi
      ''
    );

    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
      includes = lib.mkIf (!personalMac) sshHosts.includes;

      # OpenSSH keeps the first IdentityAgent it reads. Host * is the fallback.
      settings.rex-agent = lib.mkIf useRexAgent {
        header = ''Match exec "${rexAgentForwarded}"'';
        IdentityAgent = "SSH_AUTH_SOCK";
      };

      settings."*" = {
        # Rex remote hosts need to use the selected agent for Git and SSH.
        ForwardAgent = true;
        ServerAliveInterval = 0;
        ServerAliveCountMax = 3;
        HashKnownHosts = false;
        UserKnownHostsFile = "~/.ssh/known_hosts";
        ControlPersist = "no";
      }
      // lib.optionalAttrs (cfg.enable && pkgs.stdenv.hostPlatform.isDarwin) {
        IdentityAgent = darwinSocket;
      };
    };
  };
}
