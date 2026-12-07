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
        self.step = step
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

    def invoke(self, evidence="verified output"):
        for path, value in self.records.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(value))
        accept(self.run_id, evidence, **self.kwargs)

    def refused(self, message, *, evidence="verified output"):
        with self.assertRaisesRegex(ValueError, message):
            self.invoke(evidence)
        self.assertFalse(self.closed)
        self.assertFalse((self.transcript.parent / f"accepted-{self.run_id}.json").exists())

    def test_exact_block_once(self):
        self.invoke()
        self.assertEqual(self.closed, [self.block])
        with self.assertRaises(FileExistsError):
            self.invoke()
        self.assertEqual(self.closed, [self.block])

    def set_ungated_oracle(self):
        self.step.update(agent="oracle", acceptance=dict(
            status="not-required", evidenceStatus="not-required", explicit=False,
            inferredReason=["declared read-only acceptance role"],
            effectiveAcceptance=dict(level="none", explicit=False),
        ))

    def set_writer_review(self, status, review_status):
        self.step.update(agent="worker", acceptance=dict(
            status=status, evidenceStatus="checked", explicit=False,
            inferredReason=["async declared writer"],
            effectiveAcceptance=dict(level="checked", explicit=False, review=dict(agent="reviewer", required=True)),
            reviewResult=dict(status=review_status, findings=[]),
        ))

    def test_direct_ungated_oracle_uses_coordinator_evidence(self):
        self.set_ungated_oracle()
        self.invoke()
        self.assertEqual(self.closed, [self.block])
        receipt = self.transcript.parent / f"accepted-{self.run_id}.json"
        self.assertEqual(json.loads(receipt.read_text())["evidence"], "verified output")

    def test_direct_ungated_oracle_requires_nonblank_evidence(self):
        self.set_ungated_oracle()
        self.refused("nonblank --evidence required", evidence="  ")

    def test_not_required_with_higher_effective_level(self):
        self.set_ungated_oracle()
        self.step["acceptance"]["effectiveAcceptance"]["level"] = "checked"
        self.refused("effectiveAcceptance.level='none'")

    def test_direct_writer_inferred_review_is_required(self):
        self.set_writer_review("review-required", "review-required")
        self.refused("record an independent review for this run, then rerun rex-accept-worker")

    def test_checked_evidence_cannot_replace_required_review_result(self):
        self.set_writer_review("checked", "review-required")
        del self.step["acceptance"]["reviewResult"]
        self.refused("independent review is required")

    def test_direct_writer_with_completed_review(self):
        self.set_writer_review("reviewed", "reviewed")
        self.invoke()
        self.assertEqual(self.closed, [self.block])

    def test_direct_writer_review_blockers(self):
        self.set_writer_review("rejected", "blockers")
        self.refused("acceptance review did not pass.*blockers")

    def test_ungated_status_cannot_override_pending_or_blocked_review(self):
        self.set_ungated_oracle()
        for status, message in (("review-required", "independent review is required"),
                                ("blockers", "acceptance review did not pass.*blockers")):
            with self.subTest(status=status):
                self.step["acceptance"]["reviewResult"] = dict(status=status)
                self.refused(message)

    def test_rejected_acceptance(self):
        self.step["acceptance"]["status"] = "rejected"
        self.refused("run acceptance was rejected")

    def test_failed_and_running_ungated_runs(self):
        self.set_ungated_oracle()
        for state in ("failed", "running"):
            with self.subTest(state=state):
                self.status["state"] = state
                self.refused(f"run state is '{state}', expected 'complete'")

    def test_incomplete_step(self):
        self.step["status"] = "running"
        self.refused("step status is 'running', expected 'complete'")

    def test_nonzero_exit(self):
        self.set_ungated_oracle()
        self.step["exitCode"] = 1
        self.refused("step exitCode is 1, expected 0")

    def test_run_id_mismatch(self):
        self.status["runId"] = str(uuid4())
        self.refused("status runId does not match")

    def test_parent_file_mismatch(self):
        self.status["sessionId"] = str(self.transcript.parent / "pre-fork.jsonl")
        self.refused("status sessionId does not match")

    def test_workflow_run(self):
        self.status["mode"] = "workflow"
        self.refused("run mode is 'workflow', expected 'single'")

    def test_not_exactly_one_step(self):
        for steps in ([], [self.step, self.step]):
            with self.subTest(count=len(steps)):
                self.status["steps"] = steps
                self.refused("status steps must contain exactly one step")

    def test_parent(self):
        self.kwargs["parent"] = str(uuid4())
        self.refused("Pi owner record belongs to a different coordinator")

    def test_worker_in_use(self):
        self.active = self.tab
        self.refused("worker is focused")

    def test_foreign_process(self):
        self.foreground += 1
        self.refused("leased writer is not the Rex block foreground process")

    def test_subsequent_turn(self):
        self.step["endedAt"] -= 5000
        self.refused("worker transcript changed since completion")


if __name__ == "__main__":
    unittest.main()
