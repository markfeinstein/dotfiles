{ obsidianNvimSrc }:
final: prev:
let
  upstreamPkgs = import final.path {
    system = final.stdenv.hostPlatform.system;
    inherit (final) config;
  };

  # pi-sessions 0.25.0 calls pi.appendUsage(), which Pi added in 1.8.0, and
  # nixpkgs still ships 1.7.0. This override retires itself once nixpkgs
  # reaches 1.8.0; delete it then.
  piVersion = "1.8.0";
  piCodingAgent =
    if final.lib.versionAtLeast prev.pi-coding-agent.version piVersion then
      prev.pi-coding-agent
    else
      prev.pi-coding-agent.overrideAttrs (
        finalAttrs: old: {
          version = piVersion;
          src = old.src.override {
            tag = "v${piVersion}";
            hash = "sha256-2ED0qTKjbaIRfHq5Y8Rj72gGQHsTWwtDz3/cT5MwHc0=";
          };
          npmDeps = old.npmDeps.overrideAttrs {
            inherit (finalAttrs) src;
            name = "${finalAttrs.pname}-${piVersion}-npm-deps";
            outputHash = "sha256-Sl3iRL7kaEJZ7zOJV1iZarUYyw0wqAD+VrmXWK0mmC8=";
          };
          modelData = final.fetchurl {
            url = "https://registry.npmjs.org/@earendil-works/pi-ai/-/pi-ai-${piVersion}.tgz";
            hash = "sha256-X4sAL/Djj9e21GN8S8BmC6XQuDNQIBMmOCf9n0COvLw=";
          };
        }
      );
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
  pam-tid-look = final.callPackage ../packages/pam-tid-look.nix { };
  pi-coding-agent = piCodingAgent.overrideAttrs (old: {
    # Remove once Pi supports percentage-based auto-compaction natively.
    patches = (old.patches or [ ]) ++ [ ./pi-compaction-threshold-percent.patch ];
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
