# Challenge a material claim

Do not ask a second reviewer merely to agree. Identify the claim’s weakest premise, predict what evidence would defeat it, and inspect that evidence at the reviewed revision.

| Candidate | Counterevidence to seek |
|---|---|
| A caller cannot read the new format | The caller uses named fields, negotiates versions, or never receives that format. |
| An error loses data | The operation never commits, a verified rollback restores state, or the branch is unreachable under the public contract. |
| A refactor introduces a failure | Compare the exact input on both sides; it may be a pre-existing issue or an intentional contract change. |

Keep a finding when evidence supports the trigger and consequence, not merely because nothing disproved it. Source proof is sufficient when execution is unavailable. Drop a disproved claim; if the missing fact changes the decision, name it as a question and the smallest check that would settle it. Don't print discarded theories in the author’s comments.
