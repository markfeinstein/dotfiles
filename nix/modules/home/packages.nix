{
  lib,
  pkgs,
  ...
}:
let
  requirePackage =
    name:
    if builtins.hasAttr name pkgs then
      builtins.getAttr name pkgs
    else
      throw ''
        homeModules.common requires packages provided by overlays.default;
        apply the exported overlay to the Home Manager package set
      '';
  # Link only timeout: the rest of coreutils would shadow macOS ls, date and stat.
  gnuTimeout = pkgs.runCommand "gnu-timeout" { meta.mainProgram = "timeout"; } ''
    mkdir -p "$out/bin"
    ln -s ${pkgs.coreutils}/bin/timeout "$out/bin/timeout"
  '';
in
{
  home.packages = [
    pkgs._1password-cli
    pkgs.actionlint
    pkgs.claude-code
    pkgs.crush
    pkgs.gitleaks
    pkgs.markdownlint-cli
    pkgs.opencode
    pkgs.openssl
    pkgs.pi-bolt
    pkgs.presenterm
    # macOS's /usr/bin/python3 is 3.9, which rejects the f-strings agents
    # write for 3.12+ (PEP 701).
    pkgs.python3
    pkgs.shellcheck
    pkgs.tokei
    pkgs.tree
    pkgs.typst
    pkgs.wget
    gnuTimeout
    (requirePackage "git-project")
    (requirePackage "git-readonly")
  ]
  ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
    pkgs.keymapp
  ];

  assertions = [
    {
      assertion = lib.getName pkgs._1password-cli == "1password-cli";
      message = "The common package policy expects the 1Password CLI package";
    }
    {
      assertion = lib.versions.major pkgs.opencode.version == "2";
      message = "The common package policy expects OpenCode v2";
    }
  ];
}
