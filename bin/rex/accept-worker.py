"""Retire one accepted top-level local Rex worker. No tab discovery or sweeping."""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

UUID = r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_json(path):
    require(not path.is_symlink() and path.is_file() and path.stat().st_uid == os.getuid(),
            f"missing or unowned record: {path}")
    return json.loads(path.read_bytes())


def rex(*args, json_output=True):
    result = subprocess.run(["rex", "--autostart=false", "--timeout", "5s", *args],
                            capture_output=True, text=True, timeout=8, check=True)
    return json.loads(result.stdout) if json_output else None


def accept(run, evidence, *, agent, temp, parent, parent_file, anchor, call=rex):
    require(re.fullmatch(UUID, run) and evidence.strip(), "full run UUID and acceptance evidence required")
    require(re.fullmatch(UUID, parent) and re.fullmatch("block:" + UUID, anchor), "not a Rex coordinator")
    status = read_json(temp / "async-subagent-runs" / run / "status.json")
    require(status["runId"] == run and status["sessionId"] == parent_file
            and status["mode"] == "single" and status["state"] == "complete", "not this parent's completed single run")
    step, = status["steps"]
    require(step["status"] == "complete" and step["exitCode"] == 0 and
            step["acceptance"]["status"] in {"claimed", "attested", "checked", "verified", "reviewed"},
            "worker failed, has pending review, or lacks acceptance evidence")
    transcript = Path(step["sessionFile"])
    require(transcript.is_absolute() and str(transcript) == status["sessionFile"], "ambiguous transcript")
    owner_file = Path(str(transcript) + ".rex-owner.json")
    owner = read_json(owner_file)
    require(owner["version"] == 1 and owner["parentSessionId"] == parent, "different Pi owner")
    key = hashlib.sha256(str(owner_file.resolve(strict=True)).encode()).hexdigest()
    lease = read_json(agent / "rex-session-leases" / key / "owner.json")
    require(lease["runId"] == run and lease["parentSessionId"] == parent and lease["writerState"] == "running"
            and lease["canonicalSessionFile"] == str(owner_file.resolve()), "writer lease changed")
    writer = lease["writerPid"]
    require(type(writer) is int and writer > 0, "unknown worker process")

    matches = list((agent / "herdr-run-journal").glob(run + "_*.json"))
    require(len(matches) == 1, "no unique placement journal")
    journal = read_json(matches[0])["identity"]
    require(journal["runId"] == matches[0].stem and journal["machineId"] == journal["target"] == "local"
            and journal["nativeSessionId"] == owner["nativeSessionId"] and journal["cwd"] == owner["cwd"],
            "placement does not match local worker")
    session, window, block = (journal[k] for k in ("session", "tabId", "paneId"))
    require(re.fullmatch("session:" + UUID, session) and re.fullmatch("window:" + UUID, window)
            and re.fullmatch("block:" + UUID, block) and journal["terminalId"] == block != anchor,
            "invalid target or coordinator's own pane")
    view = call("session", "inspect", anchor, "--json")
    require(view["session_id"] == session, "worker or coordinator moved sessions")
    tab, = [w for w in view["windows"] if w["window_id"] == window]
    require(not (view["active_window_id"] == window and tab["focused_block_id"] == block),
            "worker is focused; leave it for the operator")
    inspected = call("block", "inspect", "-s", session, block, "--json")
    require(inspected["session_id"] == session and inspected["block"]["block_id"] == block
            and inspected["block"]["window_id"] == window, "worker moved or was replaced")
    proc = call("block", "call", "-s", session, "-b", block, "process")
    require(proc["child"]["pid"] == proc["foreground"]["pid"] == writer, "pane no longer runs the leased Pi")
    require(not transcript.is_symlink() and transcript.stat().st_mtime_ns // 1_000_000 <= step["endedAt"],
            "worker transcript changed since completion; leave it open")

    # Exclusive receipt before the only mutation: never replay an ambiguous close.
    receipt = owner_file.with_name(f"accepted-{run}.json")
    with os.fdopen(os.open(receipt, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "w") as stream:
        json.dump(dict(run=run, parent=parent, block=block, evidence=evidence), stream)
    call("block", "close", "-s", session, "-w", window, block, json_output=False)
    print(f"Retired {block}; acceptance recorded at {receipt}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run")
    parser.add_argument("--evidence", required=True)
    args = parser.parse_args()
    env = os.environ
    agent = Path(env.get("PI_CODING_AGENT_DIR") or Path.home() / ".pi/agent")
    temp = Path(env.get("PI_SUBAGENTS_TEMP_ROOT") or Path(tempfile.gettempdir()) / f"pi-subagents-uid-{os.getuid()}")
    accept(args.run, args.evidence, agent=agent / "pi-subagents", temp=temp, parent=env["PI_SESSION_ID"],
           parent_file=env["PI_SESSION_FILE"], anchor=env["REX_BLOCK"])


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError) as exc:
        sys.exit(f"rex-accept-worker: {exc}; inspect the exact target before any further action")
