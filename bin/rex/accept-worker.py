"""Retire an accepted local Rex worker, or each placed child of an accepted workflow. No tab discovery or sweeping."""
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
    require(not path.is_symlink(), f"record is a symlink: {path}")
    require(path.is_file(), f"record is missing or not a regular file: {path}")
    require(path.stat().st_uid == os.getuid(), f"record is not owned by this user: {path}")
    return json.loads(path.read_bytes())


def rex(*args, json_output=True):
    result = subprocess.run(["rex", "--autostart=false", "--timeout", "5s", *args],
                            capture_output=True, text=True, timeout=8, check=True)
    return json.loads(result.stdout) if json_output else None


def block_gone(call, session, block):
    """Rex exits 3 when the block no longer exists; any other failure is not proof."""
    try:
        call("block", "inspect", "-s", session, block, "--json")
    except subprocess.CalledProcessError as exc:
        if exc.returncode == 3:
            return True
        raise
    return False


def accept(run, evidence, *, agent, temp, parent, parent_file, anchor, no_review=None, call=rex):
    """Retire one run. A workflow run retires each child it launched; returns one line per retired run."""
    require(re.fullmatch(UUID, run), "full run UUID required")
    require(evidence.strip(), "nonblank --evidence required")
    require(no_review is None or no_review.strip(), "--no-review needs a nonblank reason")
    require(re.fullmatch(UUID, parent), "invalid coordinator Pi session ID")
    require(re.fullmatch("block:" + UUID, anchor), "invalid coordinator Rex block ID")
    status = read_json(temp / "async-subagent-runs" / run / "status.json")
    require(status["runId"] == run, "status runId does not match the requested run UUID")
    require(status["sessionId"] == parent_file, "status sessionId does not match the coordinator's Pi session file")
    kwargs = dict(agent=agent, temp=temp, parent=parent, parent_file=parent_file, anchor=anchor,
                  no_review=no_review, call=call)
    if status["mode"] in {"workflow", "parallel", "chain"}:
        return accept_children(run, status, evidence, **kwargs)
    return [accept_single(run, status, evidence, **kwargs)]


def accept_children(run, status, evidence, **kwargs):
    """Each child is its own single run with its own records; verify and retire it the same way."""
    require(status["state"] == "complete", f"workflow state is {status['state']!r}, expected 'complete'; "
            "retire its finished children by their own run UUIDs")
    steps = status["steps"]
    require(isinstance(steps, list) and steps, "workflow status lists no child steps")
    children = []
    for step in steps:
        match = re.search(f"/({UUID})/run-[0-9]+/session\\.jsonl$", str(step.get("sessionFile") or ""))
        require(match is not None, f"cannot find the child run of workflow step {step.get('agent')!r}")
        children.append(match.group(1))
    require(len(set(children)) == len(children), "workflow steps name the same child run twice")
    results, failures = [], []
    for child in children:
        try:
            status = read_json(kwargs["temp"] / "async-subagent-runs" / child / "status.json")
            require(status["runId"] == child, f"child status runId does not match {child}")
            require(status["sessionId"] == kwargs["parent_file"],
                    f"child {child} status sessionId does not match the coordinator's Pi session file")
            results.append(accept_single(child, status, evidence, **kwargs))
        except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError) as exc:
            failures.append(f"{child}: {exc}")
    if failures:
        raise ValueError("; ".join(results + [f"refused {failure}" for failure in failures]))
    return results


def accept_single(run, status, evidence, *, agent, temp, parent, parent_file, anchor, no_review, call):
    require(status["mode"] == "single", f"run mode is {status['mode']!r}, expected 'single'")
    require(status["state"] == "complete", f"run state is {status['state']!r}, expected 'complete'")
    steps = status["steps"]
    require(isinstance(steps, list) and len(steps) == 1, "status steps must contain exactly one step")
    step, = steps
    require(step["status"] == "complete", f"step status is {step['status']!r}, expected 'complete'")
    exit_code = step["exitCode"]
    require(type(exit_code) is int and exit_code == 0, f"step exitCode is {exit_code!r}, expected 0")
    acceptance = step["acceptance"]
    acceptance_status = acceptance["status"]
    effective = acceptance.get("effectiveAcceptance", {})
    review = effective.get("review")
    review_result = acceptance.get("reviewResult")
    review_status = review_result["status"] if review_result is not None else None
    require(review_result is None or review_status in {"reviewed", "review-required"},
            f"acceptance review did not pass (reviewResult.status={review_status!r})")
    require(acceptance_status != "rejected", "run acceptance was rejected")
    review_required = review is not None and review.get("required") is not False
    reviewed = (acceptance_status != "review-required" and review_status != "review-required"
                and (not review_required or acceptance_status == review_status == "reviewed"))
    # --no-review only stands in for a review that never ran; a review with findings still blocks.
    skipped_review = not reviewed and no_review is not None
    require(reviewed or skipped_review,
            "independent review is required; record an independent review for this run and rerun rex-accept-worker, "
            "or pass --no-review REASON to retire it without one")
    if acceptance_status == "not-required":
        require(effective.get("level") == "none", "not-required acceptance must have effectiveAcceptance.level='none'")
        require(review is None, "not-required acceptance has a configured review")
        require(review_result is None, "not-required acceptance has a review result")
    else:
        allowed = {"claimed", "attested", "checked", "verified", "reviewed"} | ({"review-required"} if skipped_review else set())
        require(acceptance_status in allowed, f"acceptance status {acceptance_status!r} does not permit retirement")
    transcript = Path(step["sessionFile"])
    require(transcript.is_absolute(), "step transcript path is not absolute")
    require(str(transcript) == status["sessionFile"], "step transcript does not match the run transcript")
    owner_file = Path(str(transcript) + ".rex-owner.json")
    placements = list((agent / "herdr-run-journal").glob(run + "_*.json"))
    if not owner_file.exists() and not owner_file.is_symlink() and not placements:
        return f"{run} ran without a Rex tab (no owner record or placement journal); nothing to close"
    if len(placements) == 1:
        # A read-only worker closes its own tab when it succeeds.
        placed = read_json(placements[0])["identity"]
        if block_gone(call, placed["session"], placed["paneId"]):
            return f"{run}: its Rex tab is already closed; nothing to close"
    owner = read_json(owner_file)
    require(owner["version"] == 1, "unsupported Pi owner record version")
    require(owner["parentSessionId"] == parent, "Pi owner record belongs to a different coordinator")
    key = hashlib.sha256(str(owner_file.resolve(strict=True)).encode()).hexdigest()
    lease = read_json(agent / "rex-session-leases" / key / "owner.json")
    require(lease["runId"] == run, "writer lease belongs to a different run")
    require(lease["parentSessionId"] == parent, "writer lease belongs to a different coordinator")
    require(lease["writerState"] == "running", "writer lease is not running")
    require(lease["canonicalSessionFile"] == str(owner_file.resolve()),
            "writer lease canonical session file does not match the Pi owner record")
    writer = lease["writerPid"]
    require(type(writer) is int and writer > 0, "writer lease has no valid writerPid")

    matches = placements
    require(len(matches) == 1, f"expected one placement journal for the run, found {len(matches)}")
    journal = read_json(matches[0])["identity"]
    require(journal["runId"] == matches[0].stem, "placement runId does not match the journal filename")
    require(journal["machineId"] == "local", "placement machineId is not local")
    require(journal["target"] == "local", "placement target is not local")
    require(journal["nativeSessionId"] == owner["nativeSessionId"], "placement native session does not match the Pi owner record")
    require(journal["cwd"] == owner["cwd"], "placement cwd does not match the Pi owner record")
    session, window, block = (journal[k] for k in ("session", "tabId", "paneId"))
    require(re.fullmatch("session:" + UUID, session), "invalid placement Rex session ID")
    require(re.fullmatch("window:" + UUID, window), "invalid placement Rex window ID")
    require(re.fullmatch("block:" + UUID, block), "invalid placement Rex block ID")
    require(journal["terminalId"] == block, "placement terminal ID does not match the block ID")
    require(block != anchor, "placement points to the coordinator's own block")
    view = call("session", "inspect", anchor, "--json")
    require(view["session_id"] == session, "coordinator and worker placement Rex sessions do not match")
    tabs = [w for w in view["windows"] if w["window_id"] == window]
    require(len(tabs) == 1, f"expected one placement window in the Rex session, found {len(tabs)}")
    tab, = tabs
    require(not (view["active_window_id"] == window and tab["focused_block_id"] == block),
            "worker is focused; leave it for the operator")
    inspected = call("block", "inspect", "-s", session, block, "--json")
    require(inspected["session_id"] == session, "inspected Rex block is in a different session")
    require(inspected["block"]["block_id"] == block, "inspected Rex block ID does not match placement")
    require(inspected["block"]["window_id"] == window, "inspected Rex block is in a different window")
    proc = call("block", "call", "-s", session, "-b", block, "process")
    require(proc["child"]["pid"] == writer, "Rex block child PID does not match the writer lease")
    require(proc["foreground"]["pid"] == writer, "leased writer is not the Rex block foreground process")
    require(not transcript.is_symlink(), "worker transcript is a symlink")
    require(transcript.stat().st_mtime_ns // 1_000_000 <= step["endedAt"],
            "worker transcript changed since completion; leave it open")

    # Exclusive receipt before the only mutation: never replay an ambiguous close.
    receipt = owner_file.with_name(f"accepted-{run}.json")
    with os.fdopen(os.open(receipt, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "w") as stream:
        json.dump(dict(run=run, parent=parent, block=block, evidence=evidence,
                       **({"noReview": no_review} if skipped_review else {})), stream)
    call("block", "close", "-s", session, "-w", window, block, json_output=False)
    return f"Retired {block}; acceptance recorded at {receipt}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run")
    parser.add_argument("--evidence", required=True)
    parser.add_argument("--no-review", metavar="REASON",
                        help="retire a writer whose review gate never ran; the reason is kept in the receipt")
    args = parser.parse_args()
    env = os.environ
    agent = Path(env.get("PI_CODING_AGENT_DIR") or Path.home() / ".pi/agent")
    temp = Path(env.get("PI_SUBAGENTS_TEMP_ROOT") or Path(tempfile.gettempdir()) / f"pi-subagents-uid-{os.getuid()}")
    for line in accept(args.run, args.evidence, agent=agent / "pi-subagents", temp=temp, parent=env["PI_SESSION_ID"],
                       parent_file=env["PI_SESSION_FILE"], anchor=env["REX_BLOCK"], no_review=args.no_review):
        print(line)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError) as exc:
        sys.exit(f"rex-accept-worker: {exc}; inspect the exact target before any further action")
