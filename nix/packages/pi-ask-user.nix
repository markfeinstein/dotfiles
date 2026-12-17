{ fetchurl, runCommand }:
let
  version = "0.17.2";
  tarball = fetchurl {
    url = "https://registry.npmjs.org/pi-ask-user/-/pi-ask-user-${version}.tgz";
    hash = "sha512-PByaeaZ5L2+a7GA26VtVzJAqgiOnvOJospXKfr7FFx6/bLT6MTI3Er2CMOyuv26dni2Gi0pSApzX0iVDUOKZ6A==";
  };
in
# Pi supplies the host peers at load time.
runCommand "pi-ask-user-${version}" { } ''
  mkdir -p "$out"
  tar xf ${tarball} -C "$out" --strip-components=1
  cd "$out"
  patch --fuzz=0 -p1 < ${../patches/pi-ask-user.patch}
''
