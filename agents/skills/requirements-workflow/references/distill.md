# Distill

Produce the current accepted requirements for one target, with its open
questions.

## Steps

1. Write each accepted obligation in target material as a record line. When
   the decider later changed one, keep only the current version and cite what
   it replaced. When re-distilling a set that already has IDs, keep them.
2. Write Done when as observable results: what, where, and what counts as
   passing. Name the IDs a check covers when that is not obvious.
3. Ask one question per unresolved point: two readings that would lead to
   different builds or tests, conflicting sources (both locators), a proposal
   or inferred item awaiting the decider, or a source whose ownership is
   unresolved. Add an owner or recommended answer only when known or
   defensible.

Done when every obligation the target material states, and every outcome its
goal names, is a requirement or a question.

## Size

- **Atomic task** (one obligation, one check): one cited sentence and a Done
  when line, nothing else unless a question is open.
- **Large set** (more than about twelve requirements): put the questions
  first and group requirements by delivery, or by topic within one delivery.

## Shape

Drop any line with nothing to report.

```markdown
## <target>: <one-line goal>

Sources: <source> (<locator>); Dependency: <item>; Elsewhere: <part>, belongs
to <delivery>; Excluded: <part>; Ownership unresolved: <source>; Not read:
<source>, <why>

### Requirements
R1 <actor> must <behavior>. (<locator>)
R2 <...>. (<locator>; replaces "<earlier text>", <locator>)

### Done when
- <observable result, where, passing condition> (R1, R2)

### Questions
1. <question>? <IDs; locators>.
```
