---
name: posting-review
description: Checks a draft before it is posted under the user's name or to a shared system (Jira comments and descriptions, PR descriptions, comments, reviews and replies, chat, email) by deciding whether it is worth sending, re-reading the target so it is current, and running an adversarial review of its claims. Use after drafting and before asking the user to post, and again before the write when time has passed. Not for wording or voice (human-writing) or for finding defects in a diff (code-review).
---

# Posting Review

A post costs its readers attention and the user credibility. Send fewer,
correct, current posts. Run the steps in order on every draft that will be
posted; one draft that fails a step is revised or dropped, not posted.

## 1. Worth sending

Keep a draft only when it does at least one of these for its reader:

- answers a question someone asked the user;
- records a decision, result or changed date or plan that the target and its
  linked PRs, tickets and fields do not already show;
- asks a question that blocks work, that sources the user can read do not
  answer, of the person who owns that area;
- reports a defect with a reachable consequence, or a gap that changes a
  merge, rollout or scheduling decision;
- gives the information a PR description or ticket description needs for its
  reviewers or owners to act;
- meets a posting reason the calling workflow documents (for example a
  follow-up `jira-review` keeps).

A workflow's stricter rule wins: when it drops or delays a post (a nudge
after recent progress, a cadence), this skill never brings it back.

Cut, from the draft or entirely:

- preferences, style, naming and formatting points, anything a linter or CI
  already reports, and risks with no reachable path, unless the user asked for
  them (for PR reviews, `code-review` decides what is material);
- recaps of state the target already shows (a PR opened, CI passed, a merge),
  FYIs nobody acts on, and thanks-only replies;
- a repeat ask: the same person asked the same thing, or already answered, or
  showed progress, in the last 5 working days, unless a dated consequence lands
  before they would normally reply.

When something is cut, tell the user in one `Dropped:` line what and why. A
draft with nothing left is not shown as a draft.

## 2. Current

- Read the target itself in this task (the ticket's recent comments, status
  and assignee; the PR's state, head commit, review threads and latest
  comments; the thread being replied to) and note each source's read time.
  For a PR or issue not yet created, read the intended repository, base and
  head, or project and parent, and search for an existing PR or duplicate
  issue; check the created target on read-back.
  A summary, an old session, a stale checkout or a note is a lead to check,
  not a source.
- Each factual claim (state, numbers, dates, who said what, what merged or
  deployed) needs a source read in this task. Mark anything older or unchecked
  as such in the draft, or remove it.
- Before the write, when more than about 15 minutes have passed since the
  last read or anything waited (the user's approval, a watcher, a batch),
  re-read the target and every changeable source a material claim or the ask
  rests on (a linked PR's state, a ticket's status, a deploy). If someone
  answered, anything moved, the head changed or the ask was already made,
  revise and show the new draft; otherwise post.

## 3. Adversarial review

Try to show the draft is wrong or not worth sending before the user sees it.
For each material claim ask what fact would make it wrong and where that fact
lives, then look there. Drop refuted claims; turn an unresolved one that
matters into a hedge or a question.

Also get an **independent review** when the final text, target or audience
meets any of these, checked again after every material edit:

- states live state, numbers, dates, results or a defect;
- is a PR review with findings, or a request for changes;
- @mentions, nudges or asks something of someone;
- goes to a wide or external audience (a customer, a channel, an epic or
  description many people rely on).

Only a draft that meets none of these, such as a short reply to a direct
question, needs just the in-session pass. Launch the independent review as
one read-only child with shell access (Pi: `scout`, which can run `gh`;
`reviewer` and `evidence-auditor` cannot run commands) on the model the
instructions route independent reviews to, or a different provider from the
draft's author when they name none. Review a batch of drafts in one run.
Follow [the reviewer brief](references/reviewer-brief.md) when launching it.

Treat its result as evidence: verify a challenged claim yourself before
changing the draft, apply fixes that hold up, and when it says drop and you
disagree, show the user both positions. Run it once per draft; run it again
only when a revision adds a new claim or a new trigger above. When a
required review cannot run, fails or times out, hold the draft and tell the
user why; post it without the review only when the user says so for that
draft. Approval to post is not that instruction.

## 4. Show the user

Show the final draft, its target and audience, then:

- `Checked:` the sources read with their read times in the user's timezone,
  and the review verdict (independent, in-session only, or unavailable and
  why);
- `Dropped:` only when something was cut.

Then ask to post, as `human-writing` and the target's workflow say. Approval
covers that exact text and target; step 2's re-read still applies before the
write.

For paste-ready copy the user will send themselves, run the same review but
return only the copy for its audience; report a problem that blocks sending
without naming material withheld from that audience.
