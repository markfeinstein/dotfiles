# Spec check

Check whether the change does what its originating ticket or spec asked for.
This is a separate axis from defects: code can be defect-free and implement
the wrong thing, or match the ticket and still break something. Report the two
separately and never rerank one against the other.

## Find the intent source

Look only at what belongs to the reviewed change, use the first that exists,
and record what you checked:

1. A ticket, spec or plan the user named.
2. Jira keys (`[A-Z][A-Z0-9]+-[0-9]+`) in the reviewed commits' subjects and
   bodies, the PR title and body, or the branch name when the review is of
   that branch (`local`, `staged`, `unstaged`, or a PR's head branch). The
   current checkout's branch says nothing about an older `commit` or `range`.
3. The PR description, when it states what the change must do.
4. A plan or spec file in the repository whose name matches the reviewed
   branch or feature.

Treat keys as candidates. When several tickets match, check against each, or
ask which one the change is for; say which source the verdict used.

Read a Jira ticket whole, comments included, through jira-workflow's read
path when that skill is installed: acceptance criteria often change in
comments. Read a parent or linked ticket only when the ticket defers to it.
Reads only; the review never edits Jira or the PR. Before quoting or
summarizing a comment, respect its visibility (jira-workflow's rule, where
installed): restricted material stays out of anything with a broader
audience, such as a PR comment draft.

With no intent source, skip the check and say so in the report, naming what
you searched.

## List requirements before rereading the diff

Number each requirement, quote it, and cite where it came from (description,
or comment author and date). Mark requirements that a later comment replaced,
and keep only the current version. Note any split the ticket or PR states
("this PR does the API half") so work planned for another change is not
reported as missing.

## Compare

For each requirement, decide one of:

- **Met:** cite the file and line that implements it.
- **Partial or missing:** say what is absent.
- **Wrong:** it looks implemented but behaves differently on a concrete input
  or path; give the input and the difference.
- **Elsewhere:** planned for another change by a stated split.
- **Unverified:** the available evidence cannot settle it (runtime behavior,
  config outside the diff); name the missing fact and how to check it.

Then list **unrequested** behavior changes in the diff that trace to no
requirement. Report them as questions, not defects: a refactor or fix may be
needed for the requested work.

Apply the same evidence bar as defect findings: a missing or wrong claim
needs the requirement quote and the code that shows it.

## Report

Put the result under `## Spec`, after the defect findings:

```text
## Spec
Source: PROJ-1234 description and comment by A. Person on 12-08.
- R2 partial: retries are added for uploads but not downloads (storage.py:40).
- R3 wrong: timeout applies per attempt, the ticket asks for total time
  (client.py:88; 3 attempts x 30 s = 90 s against "fail within 30 s").
- Unrequested: renames the `bucket` setting (config.py:12). Intended?
- R1 met: uploads retry three times (storage.py:31).
- R4 unverified: needs the deployed timeout setting, not in this repo.
- R5 elsewhere: stated split in the PR body.
```

A verified missing or wrong requirement that this change claims to deliver is
a known unmet requirement in the merge readiness verdict.
Unrequested changes alone do not block.
