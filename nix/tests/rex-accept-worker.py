"""Exercise real ownership records against Rex-shaped responses; never touch a live tab."""
import hashlib
import json
from pathlib import Path
import runpy
import sys
import tempfile
import unittest
from uuid import uuid4

accept = runpy.run_path(sys.argv.pop(1))["accept"]


class Retirement(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name).resolve()
        self.run_id, self.parent = str(uuid4()), str(uuid4())
        self.anchor, self.block = ["block:" + str(uuid4()) for _ in range(2)]
        self.tab, self.session = "window:" + str(uuid4()), "session:" + str(uuid4())
        self.transcript = root / "session.jsonl"
        self.transcript.touch()
        self.parent_file = str(root / "parent.jsonl")
        step = dict(status="complete", exitCode=0, acceptance={"status": "checked"},
                    sessionFile=str(self.transcript), endedAt=self.transcript.stat().st_mtime_ns // 1000000)
        self.status = dict(mode="single", state="complete", steps=[step], runId=self.run_id,
                           sessionId=self.parent_file, sessionFile=str(self.transcript))
        owner = Path(str(self.transcript) + ".rex-owner.json")
        lease = root / "rex-session-leases" / hashlib.sha256(str(owner).encode()).hexdigest() / "owner.json"
        journal = root / "herdr-run-journal" / (self.run_id + "_0123456789abcdef.json")
        self.records = {
            root / "async-subagent-runs" / self.run_id / "status.json": self.status,
            owner: dict(version=1, parentSessionId=self.parent, cwd="/project", nativeSessionId="child"),
            lease: dict(runId=self.run_id, parentSessionId=self.parent, canonicalSessionFile=str(owner),
                        writerState="running", writerPid=123),
            journal: {"identity": dict(runId=journal.stem, machineId="local", target="local", nativeSessionId="child",
                                       cwd="/project", session=self.session, tabId=self.tab, paneId=self.block,
                                       terminalId=self.block)},
        }
        self.active = "window:parent"
        self.foreground = 123
        self.closed = []
        self.kwargs = dict(agent=root, temp=root, parent=self.parent, parent_file=self.parent_file,
                           anchor=self.anchor, call=self.rex)

    def rex(self, *args, **kwargs):
        if args[:2] == ("session", "inspect"):
            return dict(session_id=self.session, active_window_id=self.active,
                        windows=[dict(window_id=self.tab, focused_block_id=self.block)])
        if args[:2] == ("block", "inspect"):
            return dict(session_id=self.session, block=dict(window_id=self.tab, block_id=self.block))
        if args[:2] == ("block", "call"):
            return dict(foreground={"pid": self.foreground}, child={"pid": 123})
        self.assertEqual(args, ("block", "close", "-s", self.session, "-w", self.tab, self.block))
        self.assertTrue((self.transcript.parent / f"accepted-{self.run_id}.json").is_file())
        self.closed.append(args[-1])

    def invoke(self):
        for path, value in self.records.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(value))
        accept(self.run_id, "verified output", **self.kwargs)

    def refused(self):
        with self.assertRaises((ValueError, FileExistsError)):
            self.invoke()
        self.assertFalse(self.closed)

    def test_exact_block_once(self):
        self.invoke()
        self.assertEqual(self.closed, [self.block])
        with self.assertRaises(FileExistsError):
            self.invoke()
        self.assertEqual(self.closed, [self.block])

    def test_pending_and_rejected(self):
        for status in ("review-required", "rejected"):
            self.status["steps"][0]["acceptance"]["status"] = status
            self.refused()

    def test_failed_and_running(self):
        for state in ("failed", "running"):
            self.status["state"] = state
            self.refused()

    def test_parent(self):
        self.kwargs["parent"] = str(uuid4())
        self.refused()

    def test_worker_in_use(self):
        self.active = self.tab
        self.refused()

    def test_foreign_process(self):
        self.foreground += 1
        self.refused()

    def test_subsequent_turn(self):
        self.status["steps"][0]["endedAt"] -= 5000
        self.refused()


if __name__ == "__main__":
    unittest.main()
