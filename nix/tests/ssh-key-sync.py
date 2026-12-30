import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

SCRIPT, SSH_KEYGEN = sys.argv[1:]
VAULT, OTHER, ITEM, NEW = (c * 26 for c in "abcd")

with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    op = home / "op"
    op.write_text(f"#!{sys.executable}\n" + '''
import json, os, pathlib, sys
home = pathlib.Path(os.environ["HOME"])
args = sys.argv[1:]
with (home / "calls").open("a") as log:
    log.write(json.dumps(args) + "\\n")
version = (home / "version").read_text()
vault, item = "a" * 26, ("d" if version == "2" else "c") * 26
if args[:2] == ["item", "list"]:
    assert args[2:] == ["--vault", vault, "--categories", "SSH Key", "--format", "json"]
    print(json.dumps([{"id": item, "vault": {"id": vault}}]))
else:
    assert args[0] == "read" and args[-1].startswith(f"op://{vault}/{item}/")
    fixture = home / ("first" if version == "1" else "second")
    if args[-1].endswith("public key"):
        print(fixture.with_suffix(".pub").read_text(), end="")
    else:
        assert args[-1].endswith("private key?ssh-format=openssh")
        if version == "fail":
            sys.exit(1)
        output = pathlib.Path(args[args.index("--out-file") + 1])
        output.write_bytes((home / "first" if version == "mismatch" else fixture).read_bytes())
''')
    op.chmod(0o700)
    for name in ("first", "second"):
        subprocess.run([SSH_KEYGEN, "-q", "-t", "ed25519", "-N", "", "-f", home / name], check=True)

    def run(mode, revision=1, vaults=(VAULT,), success=True):
        config = json.dumps({"vaults": list(vaults), "revision": revision})
        result = subprocess.run(
            [sys.executable, SCRIPT, "personal", config, op, SSH_KEYGEN, mode],
            env={**os.environ, "HOME": tmp}, capture_output=True, text=True,
        )
        assert (result.returncode == 0) == success, shlex.join(map(str, result.args)) + "\n" + result.stderr
        return result.stderr

    root = home / ".ssh/onepassword-export/personal"
    current = root / "current"
    assert "pending" in run("--check")
    assert not root.exists() and not (home / "calls").exists()
    print("ok first activation does not create state or call op")

    (home / "version").write_text("1")
    run("--sync")
    initial = current.readlink()
    key = current / f"{VAULT}-{ITEM}"
    assert key.read_bytes() == (home / "first").read_bytes()
    assert key.stat().st_mode & 0o777 == 0o600
    assert current.stat().st_mode & 0o777 == 0o700
    calls = (home / "calls").read_bytes()
    run("--check")
    run("--sync")
    assert "pending" in run("--check", vaults=(VAULT, OTHER))
    assert "pending" in run("--check", revision=2)
    assert (home / "calls").read_bytes() == calls
    print("ok only explicit pending sync calls op; revision and vault drift detected locally")

    for failure in ("fail", "mismatch"):
        (home / "version").write_text(failure)
        run("--sync", revision=2, success=False)
        assert current.readlink() == initial
        assert key.read_bytes() == (home / "first").read_bytes()
        assert sorted(p.name for p in root.iterdir()) == sorted([".lock", "current", initial.name])
    print("ok failed or invalid export preserves the previous set and removes staging files")

    (home / "version").write_text("2")
    run("--sync", revision=2)
    assert not key.exists() and not (root / initial).exists()
    replacement = current / f"{VAULT}-{NEW}"
    assert replacement.read_bytes() == (home / "second").read_bytes()
    replacement.unlink()
    assert "pending" in run("--check", revision=2)
    run("--sync", revision=2)
    assert replacement.is_file()
    print("ok completed refresh removes old keys and repairs missing files")

    current.unlink()
    current.symlink_to(home)
    calls = (home / "calls").read_bytes()
    run("--check")
    run("--sync", success=False)
    assert (home / "calls").read_bytes() == calls
    assert current.readlink() == home
    print("ok unsafe export path is rejected without contacting op")
