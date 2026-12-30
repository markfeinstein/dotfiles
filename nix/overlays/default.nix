{ obsidianNvimSrc, nixPackages }:
final: prev:
let
  upstreamPkgs = import final.path {
    system = final.stdenv.hostPlatform.system;
    inherit (final) config;
  };

in
{
  # Nightly Neovim must not change plugin/grammar check dependencies and cache keys.
  vimPlugins = upstreamPkgs.vimPlugins // {
    obsidian-nvim = final.callPackage ../packages/obsidian-nvim.nix {
      inherit (upstreamPkgs.vimPlugins) obsidian-nvim;
      src = obsidianNvimSrc;
    };
  };
  git-project = final.callPackage ../packages/git-project.nix { };
  git-readonly = final.callPackage ../packages/git-readonly.nix { };
  marksman = final.callPackage ../packages/marksman-bin.nix { };
  # Follow the latest Pi release provided by the updated nixpkgs input. Keep
  # only the local compaction compatibility patch until Pi supports it natively.
  pi-coding-agent = prev.pi-coding-agent.overrideAttrs (old: {
    # Remove once Pi supports percentage-based auto-compaction natively.
    patches = (old.patches or [ ]) ++ [ ./pi-compaction-threshold-percent.patch ];
  });
  # LLVM 23 inserted a VFS parameter before the environment-variable argument.
  # Remove once nixd calls the current ParseCommandLineOptions signature.
  nixd = prev.nixd.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace tools/nixd.cpp \
        --replace-fail '"NIXD_FLAGS");' 'nullptr, "NIXD_FLAGS");'
      substituteInPlace tools/nixd-attrset-eval.cpp \
        --replace-fail '"NIXD_NIXPKGS_EVAL_FLAGS");' 'nullptr, "NIXD_NIXPKGS_EVAL_FLAGS");'
    '';
  });

  # nixpkgs still ships Keymapp 1.3.7, which predates Wireless Voyager's
  # Bluetooth live-view and flashing support. Keep the Linux package unchanged;
  # the macOS universal build is the supported 2.x distribution.
  keymapp =
    if final.stdenv.hostPlatform.isDarwin then
      prev.keymapp.overrideAttrs (_: {
        version = "2.2.1";
        src = final.fetchurl {
          url = "https://downloads.zsa.io/files/keymapp/2.2.1/Keymapp_2.2.1_universal.dmg";
          hash = "sha256-jOhRKZAlozDyVSIu6LcOy+uyKCoTeKet04mHjAGumg0=";
        };
      })
    else
      prev.keymapp;
}
// prev.lib.optionalAttrs (prev.stdenv.hostPlatform.system == "aarch64-darwin") {
  inherit (nixPackages.packages.aarch64-darwin) pam-tid-look;
}
