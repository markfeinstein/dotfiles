{
  darwinConfigurations,
  homeConfigurations,
  system,
  lib,
  pkgs,
}:
let
  configured = darwinConfigurations.work.extendModules {
    modules = [
      {
        profile.ssh.onePasswordExport = {
          vaults = [ "xxxxxxxxxxxxxxxxxxxxxxxxxx" ];
          revision = 2;
          identities = [
            {
              host = "example.invalid";
              user = "example";
              vault = "xxxxxxxxxxxxxxxxxxxxxxxxxx";
              item = "yyyyyyyyyyyyyyyyyyyyyyyyyy";
            }
          ];
        };
      }
    ];
  };
  optedOut = configured.extendModules {
    modules = [ { profile.ssh.onePasswordExport.vaults = lib.mkForce [ ]; } ];
  };
  withoutBindings = configured.extendModules {
    modules = [ { profile.ssh.onePasswordExport.identities = lib.mkForce [ ]; } ];
  };
  homeFor = darwin: darwin.config.home-manager.users.${darwin.config.system.primaryUser};
  personal = (homeFor darwinConfigurations.personal).profile.ssh.onePasswordExport;
  work = (homeFor darwinConfigurations.work).profile.ssh.onePasswordExport;
  enabled = homeFor configured;
  disabled = homeFor optedOut;
  noBindings = homeFor withoutBindings;
  importer = home: home.home.file.".ssh/onepassword-export-sync".source;
in
assert personal.vaults == [ ] && personal.revision == 0 && personal.identities == [ ];
assert work.vaults == [ ] && work.revision == 0 && work.identities == [ ];
assert !((homeFor darwinConfigurations.personal).home.activation ? syncSshKeys);
assert !((homeFor darwinConfigurations.work).home.activation ? syncSshKeys);
assert homeConfigurations."${system}-personal".config.profile.ssh.onePasswordExport == personal;
assert homeConfigurations."${system}-work".config.profile.ssh.onePasswordExport == work;
assert !(disabled.home.activation ? syncSshKeys);
assert disabled.programs.ssh.includes == noBindings.programs.ssh.includes;
# Host binding edits are SSH config only, never export manifest changes.
assert importer enabled == importer noBindings;
assert enabled.profile.ssh.onePasswordExport.revision == 2;
assert enabled.profile.ssh.onePasswordExport.vaults == [ "xxxxxxxxxxxxxxxxxxxxxxxxxx" ];
assert importer enabled != null;
assert lib.hasInfix "--check" enabled.home.activation.syncSshKeys.data;
pkgs.runCommand "ssh-key-sync-check" { } ''
  HOME="$TMPDIR" ${importer enabled} --check 2>&1 \
    | grep -F 'ssh-key-sync: export pending'
  ${lib.getExe pkgs.python3} ${./ssh-key-sync.py} \
    ${../../bin/ssh-key-sync.py} ${lib.getExe' pkgs.openssh "ssh-keygen"}
  # Use the first Include as OpenSSH would, followed by an agent fallback.
  cfg="$TMPDIR/ssh-config"
  printf 'Include %s\nHost *\n  IdentityAgent fallback-agent\n' \
    ${lib.escapeShellArg (builtins.head enabled.programs.ssh.includes)} > "$cfg"
  export HOME="$TMPDIR/ssh-home"
  export SHELL=${pkgs.stdenv.shell}
  effective() {
    ${lib.getExe' pkgs.openssh "ssh"} -GT -F "$cfg" -l "$1" "$2"
  }
  effective example example.invalid > "$TMPDIR/before"
  grep -Fx 'identityagent fallback-agent' "$TMPDIR/before"
  key='.ssh/onepassword-export/work/current/xxxxxxxxxxxxxxxxxxxxxxxxxx-yyyyyyyyyyyyyyyyyyyyyyyyyy'
  mkdir -p "$(dirname "$HOME/$key")"
  install -m 0600 /dev/null "$HOME/$key"
  effective example example.invalid > "$TMPDIR/mapped"
  grep -Fx 'identityagent none' "$TMPDIR/mapped"
  grep -Fx 'identitiesonly yes' "$TMPDIR/mapped"
  grep -Fx "identityfile ~/$key" "$TMPDIR/mapped"
  effective other example.invalid > "$TMPDIR/other-user"
  effective example other.invalid > "$TMPDIR/other-host"
  grep -Fx 'identityagent fallback-agent' "$TMPDIR/other-user"
  grep -Fx 'identityagent fallback-agent' "$TMPDIR/other-host"
  echo 'ok mapped keys use local files only for the configured host and user'
  touch "$out"
''
