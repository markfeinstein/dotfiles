# Review

Decide whether requirement text, in a ticket, spec or design document, is
clear enough to build and test its named scope. This judges the text, not code
or rollout. Quote the original passages; restating them as R lines is not
needed.

## Checks

Look first across sections:

- Two passages that define the same thing differently, or that cannot both
  hold, including a functional rule against a quality target.
- A later decision that leaves earlier text stale.
- An outcome the goal names with no requirement or acceptance condition.
- A failure, boundary, empty or missed-run case with no stated behavior, when
  a builder would have to guess it.
- A check that tests something other than the requirement it claims to cover.

Then each requirement: two readings that lead to different builds or tests (a
vague qualifier, an escape clause, a missing actor, unit or threshold, a term
used two ways), several obligations in one statement, or no observable pass
condition. In a requirements-only ticket or spec, also flag a design choice
stated as a requirement unless it is a deliberate constraint; in a design
document, design choices are expected.

## Severity and verdict

- **Blocks:** an open choice prevents picking the right outcome or acceptance
  test. Its fix is the question for the decider, with the options; a
  recommendation, if any, is labeled as one.
- **Rework:** the intended outcome is evidenced, but the text or check needs
  repair before a builder relies on it.
- **Wording:** clarity only.

The verdict follows the worst finding: **Ready** (none, or Wording only),
**Ready with fixes** (Rework), or **Needs decisions** (any Blocks). When
decisive evidence could not be read, the verdict is **Cannot assess: missing
<X>**, with any findings from what was read.

## Shape

Number findings worst first. Propose fixes and apply none. A clean review is
one line: verdict, scope, and what was read.

```markdown
## Review: <document or ticket> (<path or key>). Scope: <named scope>

Verdict: <verdict>. <one sentence why>

1. Blocks. "<quote>" (<locator>) versus "<quote>" (<locator>): <problem>.
   Consequence: <what a builder or tester would get wrong>.
   Fix: <rewrite, or the question that settles it>.

Not checked: <what, and why>
```
