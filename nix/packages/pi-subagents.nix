{
  lib,
  buildNpmPackage,
  importNpmLock,
  jq,
  gitMinimal,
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
    jq -e '.pi.messages == "read-only"' dist-pkg/package.json >/dev/null
    runHook postBuild
  '';

  # Exercise the local patches and the upstream placement behavior they build on.
  # These tests use fixture panes, not a running Rex server or model provider.
  nativeCheckInputs = [ gitMinimal ];
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    node --experimental-strip-types --import ./test/support/isolated-temp-root.mjs --test \
      test/unit/{async-resume,core-tools,placed-prompt-acceptance,placed-resume,placed-run-owner,rex-pane-host,rex-session-restore}.test.ts
    runHook postCheck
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
