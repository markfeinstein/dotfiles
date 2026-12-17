# Elicitation

Work out requirements for a new idea by finding facts yourself and putting
decisions to the user.

## What to ask about

Ask only about unknowns whose answer changes behavior, tests or scope.
Typical places they hide: who has the problem and what is out of scope; who
may do what; data, retention and volume; error and empty states; numeric
quality targets; integrations and their failures; rollout and rollback; how
success is observed; Done when. Read the code, tickets and documents the user
pointed to before asking.

## Rounds

- A round holds the questions whose prerequisites are settled, most
  consequential first, within the question tool's limit.
- Each question stands alone with one line on why it matters. Give a
  recommended answer, worded so "yes" accepts it, only when it is defensible.
- An answer from the decider becomes an accepted requirement with the answer
  as its source; an answer from anyone else stays a proposal. Update the set
  and recompute the next round.

Done when no open unknown would change behavior, tests or scope, or the user
stops.

## Questions for someone else

When only another person can answer: for a ticket's question, draft a comment
on that ticket through jira-workflow and `human-writing`; otherwise draft a
short questionnaire, one idea per question, most important first, grouped by
recipient. Leave sending to the user.
