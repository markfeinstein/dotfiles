{
  buildNpmPackage,
  importNpmLock,
  obsidian-nvim,
  src,
}:
let
  version = "unstable-${src.shortRev or "local"}";
  evaluator = buildNpmPackage {
    pname = "obsidian-nvim-bases-runtime";
    inherit version src;
    npmDeps = importNpmLock { npmRoot = src; };
    inherit (importNpmLock) npmConfigHook;
    npmFlags = [ "--ignore-scripts" ];
    npmRebuildFlags = [ "--ignore-scripts" ];
    dontNpmBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -R node_modules "$out/node_modules"
      runHook postInstall
    '';
  };
in
obsidian-nvim.overrideAttrs (old: {
  inherit version src;
  # The worker resolves its npm dependencies relative to the plugin root.
  postInstall = (old.postInstall or "") + ''
    ln -s ${evaluator}/node_modules "$out/node_modules"
  '';
  passthru = (old.passthru or { }) // {
    revision = src.rev or "unknown";
  };
  meta = old.meta // {
    homepage = "https://github.com/markfeinstein/obsidian.nvim";
  };
})
