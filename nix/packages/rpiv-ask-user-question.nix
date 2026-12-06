{ fetchurl, runCommand }:
let
  version = "2.16.0";
  tarball =
    name: hash:
    fetchurl {
      inherit hash;
      url = "https://registry.npmjs.org/@juicesharp/${name}/-/${name}-${version}.tgz";
    };
  question = tarball "rpiv-ask-user-question" "sha512-xUXndMiLYYIIvQX9DWL357796Ub7Ji/3d1NTNtZ/kH1tUvGingJvWoBSxS2FaUgAOLPU0QK/zG4tvuBEQ3lQ8w==";
  config = tarball "rpiv-config" "sha512-T4nN/hlBYhPABUZubxDUj6nW0i+aRBjagHy3GmqJcEzHVpnLMR32V7EDDAwV7d98nmOkcuSdQi7RZPtMwt6VpA==";
in
# Upstream now passes blocked to ui.custom for both presentations. Pi supplies
# the host peers at load time.
runCommand "rpiv-ask-user-question-${version}" { } ''
  mkdir -p "$out/node_modules/@juicesharp/rpiv-config"
  tar xf ${question} -C "$out" --strip-components=1
  tar xf ${config} -C "$out/node_modules/@juicesharp/rpiv-config" --strip-components=1
''
