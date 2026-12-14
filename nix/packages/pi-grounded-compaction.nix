{
  fetchurl,
  runCommand,
  writeText,
  pi-coding-agent,
  # Written as the extension's config.json, which it reads from its own directory.
  config,
}:
let
  version = "0.3.9";
  src = fetchurl {
    url = "https://registry.npmjs.org/pi-grounded-compaction/-/pi-grounded-compaction-${version}.tgz";
    hash = "sha512-bMuSyN5LrYZYybw/L4ypWtdRlRX6Z0xRFFA/jdpNtzq5lxjSo1tZdJplwCANDAiHytP+99810uOgaaGh1s6aXA==";
  };
  configFile = writeText "pi-grounded-compaction-config.json" (builtins.toJSON config);
in
# Pi supplies the host peers at load time, but its alias table has no entry for
# the `@earendil-works/pi-ai/utils/estimate` subpath that retention.ts imports.
# Link Pi's own pi-ai so Node resolves that one subpath; aliased imports still
# map to Pi's copies. No npm install or lifecycle scripts.
runCommand "pi-grounded-compaction-${version}" { } ''
  mkdir -p "$out/node_modules/@earendil-works"
  tar xf ${src} -C "$out" --strip-components=1
  ln -s ${pi-coding-agent}/lib/node_modules/pi-monorepo/node_modules/@earendil-works/pi-ai \
    "$out/node_modules/@earendil-works/pi-ai"
  test -e "$out/node_modules/@earendil-works/pi-ai/dist/utils/estimate.js"
  cp ${configFile} "$out/extensions/grounded-compaction/config.json"
''
