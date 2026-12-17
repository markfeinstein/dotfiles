# Update

Turn a decision, answer or proposal into a private before and after proposal
for the user. A write follows only after approval, through the owning skill.

## Steps

1. **Check authority.** If the change does not come from the decider, or
   someone they named, for this delivery: leave the current requirements and
   checks unchanged, report the change as a proposal with its locator, list
   what it would affect, and draft the question for the decider. Stop there.
2. **Identity**, when the target or a supplied ledger stores IDs: the same
   obligation in clearer words keeps its ID; a changed obligation gets an
   unused ID and the old one is marked `superseded by <new ID>`; a new
   obligation is `added`; a dropped one is `withdrawn`. Otherwise quote the
   target's passage as Before.
3. **Effects.** Check the requirements, Done when checks, tickets, PRs, tests
   and documents the change could touch, in proportion to its size, and name
   what you did not check. Propose removing statements in the target's own
   text that the change contradicts.
4. **History** goes in the target's own convention, such as a dated decisions
   section, when it has one.
5. **Notes.** For Jira, follow jira-workflow on whether a change note is due,
   and draft a comment through `human-writing`. A description edit follows
   jira-workflow's description rules.

Done when the effects checked and not checked are both named.

## Shape

A one-sentence change to an ID-less target needs only Before, After and any
note. Otherwise drop the lines that do not apply.

```markdown
## Change: <what changed> (<locator of the decision>)

Before: <ID or quoted passage> (<locator>)
After: <new text>
Identity: <ID> kept | <old> superseded by <new> | <ID> added | <ID> withdrawn

Affected: <item>: <what it now needs> (<locator>)
Checked: <where>. Not checked: <where, and why>

Proposed for <audience>: <edit or note text, limited to what that audience may see>
```
