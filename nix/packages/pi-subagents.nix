{
  lib,
  buildNpmPackage,
  importNpmLock,
  jq,
  nodejs,
  src,
  rev ? "unknown",
}:
let
  # Applied in name order with no fuzz, so a release that moved the patched
  # code fails the build instead of producing a half-patched package.
  patchDir = ../patches/pi-subagents;
  patches = map (name: patchDir + "/${name}") (
    lib.sort lib.lessThan (
      lib.attrNames (lib.filterAttrs (name: _: lib.hasSuffix ".patch" name) (builtins.readDir patchDir))
    )
  );
in
# The published package is upstream's ./dist-pkg build (the source package is
# private), so build that from the tagged source with the local patches.
buildNpmPackage {
  pname = "pi-subagents";
  version = (lib.importJSON "${src}/package.json").version;
  inherit src nodejs patches;
  patchFlags = [
    "-p1"
    "--fuzz=0"
  ];

  # Hashes come from upstream's package-lock.json, so a new release needs no
  # hand-updated dependency hash.
  npmDeps = importNpmLock { npmRoot = src; };
  inherit (importNpmLock) npmConfigHook;
  npmFlags = [ "--ignore-scripts" ];
  npmRebuildFlags = [ "--ignore-scripts" ];

  nativeBuildInputs = [ jq ];

  # Type-checks against the Pi peers (devDependencies) and bundles to dist-pkg.
  buildPhase = ''
    runHook preBuild
    node scripts/build-package.mjs
    runHook postBuild
  '';

  # Ship only what `npm ci --omit=dev --omit=optional` would install: the
  # runtime dependencies. Pi supplies its own packages as peers at load time.
  installPhase = ''
    runHook preInstall
    cp -R dist-pkg "$out"
    chmod -R u+w "$out"
    mkdir -p "$out/node_modules"
    jq -r '.packages | to_entries[]
      | select(.key | test("^node_modules/(@[^/]+/)?[^/]+$"))
      | select((.value.dev or .value.optional or .value.peer or .value.devOptional) | not)
      | .key' package-lock.json \
      | while IFS= read -r dependency; do
          mkdir -p "$out/$(dirname "$dependency")"
          cp -R "$dependency" "$out/$dependency"
        done
    printf '%s\n' ${lib.escapeShellArg rev} >"$out/SOURCE_REVISION"
    runHook postInstall
  '';

  dontNpmInstall = true;

  meta = {
    description = "pi-subagents from the newest upstream release tag, with local patches";
    homepage = "https://github.com/nicobailon/pi-subagents";
    license = lib.licenses.mit;
  };
}
