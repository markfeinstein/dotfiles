{
  fetchurl,
  runCommand,
  writeText,
  # Written as the extension's config.json, which it reads from its own directory.
  config,
}:
let
  version = "0.3.10";
  src = fetchurl {
    url = "https://registry.npmjs.org/pi-grounded-compaction/-/pi-grounded-compaction-${version}.tgz";
    hash = "sha512-90VrQqXO0dBP4ebgaLu1E6ro7UMklLurxTjXSlw9Sm916AQEPNUScm/TYRdxK7tvLRB+rK6pbjLh99xf4CeNNw==";
  };
  configFile = writeText "pi-grounded-compaction-config.json" (builtins.toJSON config);
in
# Pi supplies the host peers at load time through its import aliases. No npm
# install or lifecycle scripts.
runCommand "pi-grounded-compaction-${version}" { } ''
  mkdir -p "$out"
  tar xf ${src} -C "$out" --strip-components=1
  cp ${configFile} "$out/extensions/grounded-compaction/config.json"
''
