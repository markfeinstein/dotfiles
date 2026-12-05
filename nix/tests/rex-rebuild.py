"""Check rex-rebuild against a command fixture; --live uses an isolated Rex server."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from uuid import uuid4

SCRIPT = Path(sys.argv.pop(1)).resolve()
LIVE = "--live" in sys.argv
if LIVE:
    sys.argv.remove("--live")


class Rebuild(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="rex-rebuild.", dir="/tmp" if LIVE else None)
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.anchor = "block:" + str(uuid4())
        self.block = "block:" + str(uuid4())
        self.env = {**os.environ, "PATH": f"{self.root}:{os.environ['PATH']}", "REX_BLOCK": self.anchor}
        self.rex = shutil.which("rex")
        self.command("rebuild", '#!/bin/sh\n[ "$1" = --message ] && [ "$2" = "two words" ] || exit 23\n'
                     'case "$3" in missing) echo no-result;; *) echo "Result: fixture";; esac\n'
                     '[ "$3" != fail ] || exit 7\n')
        if not LIVE:
            self.command("rex", """#!PYTHON
import json, os, subprocess, sys
from pathlib import Path
root = Path(__file__).parent
args = sys.argv[2:]
anchor, block = os.environ["REX_BLOCK"], os.environ["TEST_BLOCK"]
if args[0] == "split":
    assert args[1:5] == ["-s", anchor, "-b", anchor] and "--keep-open" in args and "--wait" in args
    cmd = args[args.index("--") + 1:]
    assert Path(cmd[0]) == root / "rebuild"
    p = subprocess.run(cmd, capture_output=True)
    (root / "output").write_bytes(p.stdout)
    print(json.dumps({"block_ids": [block, anchor]}))
    sys.exit(p.returncode)
elif args[0] == "capture":
    assert args[4] == block
    print((root / "output").read_text())
elif args[:2] == ["block", "call"]:
    assert args[-2:] == [block, "process"]
    print('{"last_exit":{"exit_code":0}}')
else:
    assert args == ["block", "close", "-s", anchor, block]
    (root / "closed").touch()
""".replace("PYTHON", sys.executable))
            self.env["TEST_BLOCK"] = self.block
            return
        # No operator session, app, profile activation, or real rebuild executable.
        self.env["REX_SERVER"] = f"unix://{self.root}/s.sock"
        self.env.pop("REX_SESSION", None)
        config = self.root / "config.lua"
        config.touch()
        server = subprocess.Popen([self.rex, "server", "run", "--listen", self.env["REX_SERVER"],
                                   "--restore=false", "--state-dir", str(self.root / "state"), "--config", str(config)],
                                  env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        def stop():
            server.terminate()
            server.wait(timeout=10)
        self.addCleanup(stop)
        for _ in range(100):
            if (self.root / "s.sock").exists():
                break
            time.sleep(0.03)
        created = self.inspect("new", "fixture", "--json", "--shell=none", "--", "/bin/sleep", "60")
        self.session = created["session_id"]
        self.env["REX_BLOCK"] = created["initial_windows"][0]["block_ids"][0]

    def command(self, name, content):
        file = self.root / name
        file.write_text(content)
        file.chmod(0o700)

    def inspect(self, *args):
        return json.loads(subprocess.check_output(
            [self.rex, "--autostart=false", "-S", self.env["REX_SERVER"], *args], env=self.env, timeout=8))

    def check(self, case, code, closed):
        p = subprocess.run(["bash", str(SCRIPT), "--message", "two words", case], env=self.env,
                           capture_output=True, text=True, timeout=15)
        self.assertEqual(p.returncode, code, (p.stdout, p.stderr))
        if case != "missing":
            self.assertIn("Result: fixture", p.stdout)
        if LIVE:
            windows = self.inspect("session", "inspect", self.session, "--json")["windows"]
            self.assertEqual(len(windows), 1)
            ids = [b["block_id"] for l in windows[0]["layers"] for b in l["blocks"]]
            self.assertIn(self.env["REX_BLOCK"], ids)
            self.assertEqual(len(ids), 1 if closed else 2)
        else:
            self.assertEqual((self.root / "closed").exists(), closed)

    def test_success(self):
        self.check("success", 0, True)

    def test_failure(self):
        self.check("fail", 7, False)

    def test_missing_summary(self):
        self.check("missing", 1, False)


if __name__ == "__main__":
    unittest.main()
