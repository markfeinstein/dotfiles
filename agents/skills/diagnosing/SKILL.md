---
name: diagnosing
description: Diagnoses hard bugs, regressions, flaky failures and slowdowns by building a reproducing feedback loop before theorizing, then minimizing, testing ranked falsifiable hypotheses, proving the cause and locking it in with a regression test. Use when asked to debug, diagnose or find the root cause of something broken, failing, flaky or slow; not for reviewing a diff (code-review) or for explaining behavior that works as designed.
---

# Diagnosing

Find the cause of a failure from a **red loop**: one command that goes red on
the reported symptom and green once it is fixed. With a red loop, bisection,
hypotheses and probes become mechanical. Spend most of the effort on Phase 1.

Skip a phase only with a stated reason. Show commands and output with every
secret replaced by `<REDACTED>`; keep credentials in the environment the loop
reads, and quote only the lines that carry the signal.

Run active probes (requests, replays, repeated or parallel runs, load) against
a local or isolated copy. Against a shared or live environment, each write,
replay or load test needs approval for that action; read-only queries follow
the environment's usual access rules.

## Phase 0: Confirm the defect

State the expected behavior, the observed behavior, and the source that says
which is right (a spec, ticket, test, doc or the user). When the source says
the observed behavior is intended, report that with the citation and stop.

For a regression, build the timeline: the last known good and first known bad
state, and when each candidate change actually reached the failing
environment (apply, deploy or install time, not merge time).

## Phase 1: Build the loop

Try, roughly in this order, whichever reaches the failing path first:

1. A failing test at the seam where the symptom shows.
2. A request script (`curl`, a client call) against a local or isolated
   service.
3. A CLI run on a fixture input, diffed against a known-good output.
4. A replay of a captured payload, request or event log through the code path.
5. A minimal harness: one service or VM with stubbed dependencies.
6. A differential run: the same input through good and bad versions or
   configs.
7. A bisection script for `git bisect run` between known good and bad states.
8. A read-only query that counts the symptom in live logs or metrics over a
   stated time window, for failures only production shows.
9. A human-in-the-loop script, last: exact steps for the user, with the result
   pasted back.

Then **tighten** it: faster (narrow scope, cache setup), sharper (assert the
exact symptom, not "no crash"), more deterministic (pin time, seed random
inputs, isolate the filesystem). For a flaky failure, raise the reproduction
rate (repeat, parallelize, add load, widen timing windows) until most runs go
red.

**Done when** you can name one loop, already run with its output shown, that
drives the real failing path or observes it directly, asserts the user's exact
symptom, and has a repeatable verdict: the same result each run, or for a
flaky failure a failure count over a stated number of trials, or for a live
query a count over a stated window. Prefer a loop that finishes in seconds to
a few minutes and runs unattended; a human-in-the-loop loop counts when its
steps and results are recorded. Hypotheses come after this loop exists.

If no loop is possible, say so, list what you tried, and ask for one of:
access to an environment that reproduces it, a captured artifact (log, HAR,
core dump, timestamps), or approval for temporary instrumentation.

## Phase 2: Reproduce and minimize

Run the loop and confirm it shows the user's failure, not a nearby one. Then
cut inputs, config, data and steps one at a time, rerunning after each cut.
**Done when** removing any remaining element turns the loop green.

## Phase 3: Hypothesize

Write three to five ranked hypotheses, each with a prediction: "If X is the
cause, changing Y makes the loop green." Discard any you cannot phrase that
way. Show the ranked list to the user, who may know of a recent change or an
excluded cause, and continue with your ranking while waiting.

## Phase 4: Prove the cause

Each probe tests one prediction and changes one variable. Prefer a debugger or
REPL, then targeted logs at the boundary that separates hypotheses. Prefix
every temporary log line with one tag such as `[DEBUG-a4f2]` so cleanup is a
single search. For slowdowns, measure a baseline first, then bisect on the
measurement.

Flipping one variable so the loop goes green, and back so it goes red again,
proves that variable controls the failure. Call it the root cause only when
you can also show how it produces the symptom; otherwise report it as a
trigger and keep looking for the mechanism. A cause inferred only from
reading code is a hypothesis; label it as source evidence until a loop
confirms it.

When the user asked only for a diagnosis, stop here and report the proven
cause with a proposed fix and regression test.

## Phase 5: Fix and lock it in

Turn the minimized repro into a regression test at a seam that exercises the
real failing pattern, and watch it fail before the fix. When no such seam
exists, record that as a finding instead of writing a shallow test. Apply the
fix, watch the test pass, then rerun the original Phase 1 loop.

## Phase 6: Clean up and report

- The original loop is green and the regression test passes, or the missing
  seam is documented.
- A search for the debug tag finds nothing.
- Throwaway harnesses and scratch directories are removed or clearly marked.
- The report and the commit or PR message state the proven cause, the
  green-and-red-again evidence, and the loop command, so the next person can
  rerun it.
