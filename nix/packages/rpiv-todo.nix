{ fetchurl, runCommand }:
let
  version = "2.16.0";
  tarball =
    name: hash:
    fetchurl {
      inherit hash;
      url = "https://registry.npmjs.org/@juicesharp/${name}/-/${name}-${version}.tgz";
    };
  todo = tarball "rpiv-todo" "sha512-grswKNfdkIWOhKTeMen3jW3vzVmgV7bTBjyoi3EhnTXASG40+t04RbPb68ww+oqkqbjiTnxHZGvGwwaCzUZ1Fw==";
  config = tarball "rpiv-config" "sha512-T4nN/hlBYhPABUZubxDUj6nW0i+aRBjagHy3GmqJcEzHVpnLMR32V7EDDAwV7d98nmOkcuSdQi7RZPtMwt6VpA==";
in
# Drop this package override when upstream offers a config option to start
# the overlay collapsed. Pi supplies the host peers at load time.
runCommand "rpiv-todo-${version}" { } ''
  mkdir -p "$out/node_modules/@juicesharp/rpiv-config"
  tar xf ${todo} -C "$out" --strip-components=1
  tar xf ${config} -C "$out/node_modules/@juicesharp/rpiv-config" --strip-components=1
  cd "$out"
  patch --fuzz=0 -p1 < ${../patches/rpiv-todo-start-collapsed.patch}
''
