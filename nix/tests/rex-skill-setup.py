"""Check bin/rex/skill-setup against a fake rex in a temporary home; never touches real agent config."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPT = Path(sys.argv.pop(1)).resolve()
JQ = shutil.which("jq")
COREUTILS = str(Path(shutil.which("timeout")).resolve().parent)

# The fake rex reads its status from status.json and logs every setup call.
# A setup marks the agent's items, and any harness sharing its skill path,
# current, and records the session-naming choice, like the real CLI. Agents
# named in stays-outdated keep their state, like a skill that Rex rewrites
# for another harness right after.
FAKE_REX = """#!PYTHON
import json, signal, sys, time
from pathlib import Path
root = Path(__file__).parent
args = sys.argv[1:]
assert args[0] == "--autostart=false", args
args = args[1:]
if (root / "hang").exists():
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    time.sleep(60)
status = json.loads((root / "status.json").read_text())
if args[:2] == ["skill", "status"]:
    if (root / "status-fails").exists():
        sys.exit(1)
    print(json.dumps(status))
    sys.exit(0)
assert args[:2] == ["skill", "setup"], args
with open(root / "setup.log", "a") as log:
    log.write(" ".join(args) + "\\n")
if "--dry-run" in args:
    sys.exit(0)
agent = args[args.index("--agent") + 1]
sticky = (root / "stays-outdated").read_text().split() if (root / "stays-outdated").exists() else []
paths = {i.get("path") for h in status["harnesses"] if h["id"] == agent for i in h["items"] if i["kind"] == "skill"}
for harness in status["harnesses"]:
    if harness["id"] == agent:
        harness["session_naming"] = "--session-naming=false" not in args
    for item in harness["items"]:
        if harness["id"] == agent or (item["kind"] == "skill" and item.get("path") in paths):
            if item["state"] != "unsupported" and harness["id"] not in sticky:
                item["state"] = "current"
(root / "status.json").write_text(json.dumps(status))
""".replace("PYTHON", sys.executable)


class SkillSetup(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="rex-skill-setup.")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.rex = self.home / "rex"
        self.rex.write_text(FAKE_REX)
        self.rex.chmod(0o755)

    def status(self, naming=None, **harnesses):
        paths = {"claude": ".claude/skills/rex", "codex": ".agents/skills/rex",
                 "opencode": ".agents/skills/rex", "pi": ".agents/skills/rex"}
        hooks = {"claude": "current", "codex": "missing", "opencode": "unsupported", "pi": "unsupported"}
        report = {"scope": "user", "harnesses": []}
        for harness, path in paths.items():
            state = harnesses.get(harness)
            entry = {"id": harness, "detected": state is not None, "items": [
                {"kind": "skill", "path": str(self.home / path), "state": state or "missing"},
                {"kind": "hook", "state": hooks[harness]},
            ]}
            if (naming or {}).get(harness) is not None:
                entry["session_naming"] = naming[harness]
            report["harnesses"].append(entry)
        (self.home / "status.json").write_text(json.dumps(report))

    def run_script(self, rex=None, **env):
        started = time.monotonic()
        result = subprocess.run(["bash", str(SCRIPT), str(rex or self.rex), JQ, COREUTILS], capture_output=True,
                                text=True, timeout=30, env={"PATH": os.environ["PATH"], "HOME": str(self.home), **env})
        self.elapsed = time.monotonic() - started
        self.assertEqual(result.returncode, 0, result.stderr)
        log = self.home / "setup.log"
        return (log.read_text().splitlines() if log.exists() else []), result.stderr

    def test_everything_current_with_naming_off_does_nothing(self):
        self.status(claude="current", opencode="current", pi="current", naming={"claude": False})
        self.assertEqual(self.run_script(), ([], ""))

    def test_missing_skills_are_installed_once_per_shared_directory(self):
        self.status(claude="missing", opencode="missing", pi="missing")
        setups, _ = self.run_script()
        self.assertEqual(setups, ["skill setup --agent claude --session-naming=false",
                                  "skill setup --agent opencode --session-naming=false"])

    def test_session_naming_on_is_turned_off_even_when_current(self):
        self.status(claude="current", naming={"claude": True})
        self.assertEqual(self.run_script()[0], ["skill setup --agent claude --session-naming=false"])
        self.assertEqual(self.run_script()[0], ["skill setup --agent claude --session-naming=false"])

    def test_a_foreign_skill_is_never_forced(self):
        self.status(claude="foreign", opencode="foreign", pi="foreign")
        setups, stderr = self.run_script()
        self.assertEqual(setups, [])
        for harness in ("claude", "opencode", "pi"):
            self.assertIn(f"the {harness} skill", stderr)
        self.assertIn("was not installed by Rex, so it was left alone", stderr)
        self.assertIn("rex skill setup --agent claude --force --session-naming=false", stderr)

    def test_dry_run_passes_dry_run(self):
        self.status(claude="missing")
        self.assertEqual(self.run_script(DRY_RUN_CMD="echo")[0],
                         ["skill setup --agent claude --session-naming=false --dry-run"])

    def write_skills(self, claude="stub\n", shared="stub\n"):
        self.claude = self.home / ".claude/skills/rex"
        self.shared = self.home / ".agents/skills/rex"
        for path, text in ((self.claude, claude), (self.shared, shared)):
            path.mkdir(parents=True)
            (path / "SKILL.md").write_text(text)

    def test_an_identical_claude_copy_becomes_a_link_to_the_shared_skill(self):
        self.status(claude="current", pi="current")
        self.write_skills()
        self.assertEqual(self.run_script(), ([], ""))
        self.assertTrue(self.claude.is_symlink())
        self.assertEqual(os.readlink(self.claude), str(self.shared))
        self.assertEqual((self.claude / "SKILL.md").read_text(), "stub\n")
        # The link is current, so later runs leave it alone.
        self.assertEqual(self.run_script(), ([], ""))
        self.assertTrue(self.claude.is_symlink())

    def test_a_different_or_cluttered_claude_copy_stays_a_copy(self):
        self.status(claude="current", pi="current")
        self.write_skills(claude="claude stub\n")
        self.assertEqual(self.run_script(), ([], ""))
        self.assertFalse(self.claude.is_symlink())
        (self.claude / "SKILL.md").write_text("stub\n")
        (self.claude / "notes.md").write_text("mine\n")
        _, stderr = self.run_script()
        self.assertIn("holds files besides SKILL.md", stderr)
        self.assertFalse(self.claude.is_symlink())
        self.assertTrue((self.claude / "notes.md").exists())

    def test_no_link_without_a_detected_shared_harness_or_on_dry_run(self):
        self.status(claude="current")
        self.write_skills()
        self.run_script()
        self.assertFalse(self.claude.is_symlink())
        self.status(claude="current", pi="current")
        self.run_script(DRY_RUN_CMD="echo")
        self.assertFalse(self.claude.is_symlink())

    def test_a_link_that_stops_being_current_gets_its_own_copy_back(self):
        self.status(claude="outdated", pi="current")
        self.write_skills()
        (self.claude / "SKILL.md").unlink()
        self.claude.rmdir()
        self.claude.symlink_to(self.shared)
        (self.home / "stays-outdated").write_text("claude")
        setups, stderr = self.run_script()
        self.assertEqual(setups, ["skill setup --agent claude --session-naming=false"] * 2)
        self.assertIn("gets its own copy again", stderr)
        self.assertFalse(self.claude.is_symlink())
        self.assertTrue((self.shared / "SKILL.md").exists())

    def test_failures_and_stalls_never_fail_activation(self):
        self.status(claude="missing")
        (self.home / "status-fails").touch()
        self.assertIn("rex skill status failed or timed out", self.run_script()[1])
        (self.home / "status-fails").unlink()
        # A rex that ignores TERM is killed after the grace period.
        (self.home / "hang").touch()
        _, stderr = self.run_script(REX_SKILL_SETUP_DEADLINE="1s")
        self.assertIn("timed out", stderr)
        self.assertLess(self.elapsed, 15)
        _, stderr = self.run_script(rex="/nonexistent/rex")
        self.assertIn("bundled Rex CLI is not installed", stderr)


if __name__ == "__main__":
    unittest.main()
