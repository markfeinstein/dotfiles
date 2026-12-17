# Ship recommendation

Evaluate all challenged findings before presentation caps. State the revision, scope and material checks. A severity label is not itself a reason to block.

- **Ship (code review):** no verified blocker or material unresolved technical question in the reviewed scope. Nonblocking comments are compatible with shipping.
- **Don’t ship yet:** cite the verified blocker or known unmet requirement, the concrete impact and the smallest change or check that clears it.
- **Insufficient evidence:** name the missing fact, why the answer changes the recommendation, and how to resolve it. Pending or unobserved CI is not a failed test.

Keep the technical verdict separate from PR state: e.g., “Ship from code review; required CI not verified.” Say “ready to merge” only with current evidence of applicable checks, approvals and other required gates for that head. Use pull-request-workflow for that lookup. A review of one function cannot clear an entire PR; a recommendation never performs an approval or merge.
