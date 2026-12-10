# Wording Agent-Facing Text

Use this reference when writing, tightening or reviewing the sentences of a
skill, its description, or a reference it links. Each heuristic is a review
question; a finding names the sentence and the smaller replacement.

## No-op sentences

A sentence earns its place only if the model behaves differently with it than
without it. "Be careful", "write clear code" and "think step by step" usually
restate the default. Delete the whole sentence rather than trimming words.
Whether something is a no-op depends on the model, so settle disagreements by
running the skill with and without the sentence, as the Evaluation reference
describes, not by argument. A word too weak to move the
default ("thorough") is also a no-op; replace it with a stronger one
("exhaustive: every file") or drop it.

## Positive instructions

A prohibition puts the unwanted behavior into context and can make it more
likely. State the behavior you want: "write one-line comments" rather than
"don't write long comments". Keep a prohibition only for a hard guardrail that
has no positive form, and pair it with the positive target.

## Leading words

A familiar word the model already understands can replace a sentence that
keeps describing the same idea: *tight* for "fast, deterministic and cheap",
*red* for "fails on this specific bug". Define it once, then repeat the word,
not the definition. Look for a phrase or list restated at several sites; it
usually collapses into one such word. Prefer an existing word to a coined
one, which costs definition tokens and recruits no prior knowledge.

## Lookups versus knowledge

The environment is already a source of truth: config files, `--help` output,
scripts, directory layout. A sentence that copies one of those is a cache: it
goes stale and costs context on every activation. Keep what the agent cannot
find by looking (an unwritten convention, the reason for a choice, a gotcha
no config reveals) and replace cheap lookups with the command or path that
answers them. Copy a fact only when looking it up is expensive or risky.

## Completion criteria

End each step with a condition the agent can check. A vague end ("once you
understand the problem") invites stopping early, especially when later steps
are visible. Make the end both checkable and demanding: "every changed file
listed with its consumer" drives more work than "summarize the changes". When
a fuzzy step still gets rushed, move the later steps behind a real context
boundary (a separate file loaded later, or a child agent); a reference read
in the same context does not hide them.

## Pointers and descriptions

A description, a link condition and an instruction-file line that names a doc
all decide when material gets read, so their wording matters more than the
target's. Put the triggering word first, give one trigger per distinct case
(synonyms for the same case are one trigger), and leave out what the body
already says about itself. When a needed reference is skipped, sharpen the
pointer before inlining the material.

## Single source and sediment

Keep each meaning in one place so a behavior change is a one-place edit.
Scattered fragments of one rule and repeated copies of it both cost tokens
and drift apart. Review for sediment: lines about removed features, old
incidents or superseded tools that survive because deleting felt risky.
