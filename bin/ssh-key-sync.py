"""Export explicitly selected 1Password vaults as one local SSH key set."""

import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

ID = r"[a-z0-9]{26}"
GENERATION = r"set-[a-z0-9_]{8}"


def owned(path, kind, mode=None):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return False
    return (
        kind(info.st_mode)
        and info.st_uid == os.getuid()
        and (mode is None or stat.S_IMODE(info.st_mode) == mode)
    )


def check_directory(path, mode=None):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return
    permissions = stat.S_IMODE(info.st_mode)
    if (
        not stat.S_ISDIR(info.st_mode)
        or info.st_uid != os.getuid()
        or permissions & 0o022
        or (mode is not None and permissions != mode)
    ):
        raise ValueError(f"unsafe directory: {path}")


def current_set(root):
    current = root / "current"
    if not current.exists() and not current.is_symlink():
        return None
    if not current.is_symlink() or not re.fullmatch(GENERATION, os.readlink(current)):
        raise ValueError(f"unsafe export pointer: {current}")
    target = root / os.readlink(current)
    check_directory(target, 0o700)
    return target


def matches(generation, desired):
    if generation is None or not owned(generation / "manifest.json", stat.S_ISREG, 0o600):
        return False
    try:
        manifest = json.loads((generation / "manifest.json").read_text())
        files = manifest["keys"]
        return (
            manifest["desired"] == desired
            and isinstance(files, list)
            and all(
                isinstance(name, str)
                and re.fullmatch(f"{ID}-{ID}", name)
                and name.split("-", 1)[0] in desired["vaults"]
                and owned(generation / name, stat.S_ISREG, 0o600)
                and owned(generation / (name + ".pub"), stat.S_ISREG, 0o600)
                for name in files
            )
        )
    except (ValueError, KeyError, TypeError):
        return False


def read_field(op, vault, item, field, destination=None):
    for section in ("", "ssh key/"):
        reference = f"op://{vault}/{item}/{section}{field}"
        args = [op, "read"]
        if destination is not None:
            destination.unlink(missing_ok=True)
            args += ["--file-mode", "0600", "--out-file", destination]
            reference += "?ssh-format=openssh"
        result = subprocess.run(
            args + [reference],
            stdout=subprocess.PIPE if destination is None else subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if result.returncode == 0:
            return result.stdout
    raise ValueError(f"could not read {field} for {vault}/{item}")


def export_set(stage, desired, op, ssh_keygen):
    files = []
    for vault in desired["vaults"]:
        listing = subprocess.run(
            [op, "item", "list", "--vault", vault, "--categories", "SSH Key", "--format", "json"],
            stdout=subprocess.PIPE, check=True,
        )
        items = json.loads(listing.stdout)
        if not isinstance(items, list):
            raise ValueError(f"invalid inventory for vault {vault}")
        for item in items:
            item_id = item["id"]
            if item["vault"]["id"] != vault or not re.fullmatch(ID, item_id):
                raise ValueError(f"unexpected item in inventory for vault {vault}")
            name = f"{vault}-{item_id}"
            if name in files:
                raise ValueError(f"duplicate item in inventory for vault {vault}")
            private = stage / name
            public = read_field(op, vault, item_id, "public key").split()
            read_field(op, vault, item_id, "private key", private)
            if not owned(private, stat.S_ISREG, 0o600):
                raise ValueError(f"exported key has unsafe permissions: {name}")
            derived = subprocess.run(
                [ssh_keygen, "-y", "-P", "", "-f", private],
                stdin=subprocess.DEVNULL, capture_output=True, check=True,
            ).stdout.split()
            if len(derived) < 2 or derived[:2] != public[:2]:
                raise ValueError(f"public and private keys do not match: {name}")
            private.with_suffix(".pub").write_bytes(b" ".join(derived[:2]) + b"\n")
            files.append(name)
    (stage / "manifest.json").write_text(json.dumps({"desired": desired, "keys": sorted(files)}) + "\n")


def sync(root, desired, op, ssh_keygen):
    for path in (root.parent.parent, root.parent, root):
        path.mkdir(mode=0o700, exist_ok=True)
    flags = os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK
    with os.fdopen(os.open(root / ".lock", flags, 0o600), "rb") as lock:
        info = os.fstat(lock.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o600:
            raise ValueError("unsafe export lock")
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        previous = current_set(root)
        if matches(previous, desired):
            return
        stage = Path(tempfile.mkdtemp(prefix="set-", dir=root))
        pointer = root / "current"
        try:
            export_set(stage, desired, op, ssh_keygen)
            pending = stage / ".publish"
            pending.symlink_to(stage.name)
            pending.replace(pointer)
        finally:
            if not pointer.is_symlink() or os.readlink(pointer) != stage.name:
                shutil.rmtree(stage)
        if previous is not None and previous.exists():
            try:
                shutil.rmtree(previous)
            except OSError:
                print(f"ssh-key-sync: remove retired key set manually: {previous}", file=sys.stderr)
        print(f"ssh-key-sync: refreshed {pointer}")


def main():
    profile, config, op, ssh_keygen, mode = sys.argv[1:]
    if mode not in ("--check", "--sync") or profile not in ("personal", "work", "default"):
        sys.exit("ssh-key-sync: invalid invocation")
    desired = json.loads(config)
    if not desired["vaults"] or not all(re.fullmatch(ID, vault) for vault in desired["vaults"]):
        sys.exit("ssh-key-sync: configure explicit 1Password vault IDs")
    desired["vaults"] = sorted(set(desired["vaults"]))
    os.umask(0o077)
    root = Path.home() / ".ssh" / "onepassword-export" / profile
    try:
        check_directory(root.parent.parent)
        check_directory(root.parent, 0o700)
        check_directory(root, 0o700)
        if matches(current_set(root), desired):
            return 0
        if mode == "--check":
            print("ssh-key-sync: export pending; rerun rebuild with --sync-ssh-keys to import", file=sys.stderr)
        else:
            sync(root, desired, op, ssh_keygen)
        return 0
    except (OSError, ValueError, TypeError, KeyError, subprocess.CalledProcessError, KeyboardInterrupt) as error:
        detail = str(error) or "cancelled"
        print(f"ssh-key-sync: {detail}", file=sys.stderr)
        return 0 if mode == "--check" else 1


if __name__ == "__main__":
    sys.exit(main())
