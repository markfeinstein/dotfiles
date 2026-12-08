{
  fetchurl,
  runCommand,
  writeText,
  pi-coding-agent,
  # Written as the extension's config.json, which it reads from its own directory.
  config,
}:
let
  version = "0.3.8";
  src = fetchurl {
    url = "https://registry.npmjs.org/pi-grounded-compaction/-/pi-grounded-compaction-${version}.tgz";
    hash = "sha512-iDd5VgvLH/IQH0hgsziaC6NH5/OhxW40vyZPNlW0H9HwbKIl15Z5CaQL3NbtKMZ6QN6KPALZUx4PLXsmDUaZRQ==";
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
