# Requirements spec

Use this only when the target has no format of its own. Jira descriptions
follow jira-workflow, and a repository with a spec convention keeps its own
layout.

- Requirements holds accepted record lines only. Proposals and inferred items
  go under Open questions.
- Status starts at Draft. Mark it Agreed only with evidence that the decider
  accepted the whole set.
- Keep how it gets built in a design document linked from the header.
- Drop any section or field with nothing to say.

```markdown
# <Feature>: requirements

Status: <Draft | Agreed | Superseded by <link>>. Owner: <person>.
Updated: <date>. Ticket: <key>. Design: <link>

## Goal
<The problem as one specific story: who hits it, what happens today, why now.>

## Scope
In: <...>
Out: <things that could reasonably be in scope but are not, and why>

## Requirements
R1 <actor> must <behavior>. (<locator>)

## Done when
- <observable result, where, passing condition> (R1)

## Constraints and assumptions
- Constraint: <fixed by someone else> (<locator>)
- Assumption: <believed true, not verified>; check by <how>

## Decisions
| Question | Decision | Who, when |
| --- | --- | --- |

## Open questions
1. <question>? Owner: <person>.
```
