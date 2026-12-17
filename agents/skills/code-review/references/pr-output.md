# PR drafts (not submission)

Load human-writing before drafting text for the user to post, and run posting-review on the drafts before asking to post them; this skill's severity and blocking judgment decide which findings are material. Ask for no extra PR metadata when the request only needs wording and the diff evidence is already sufficient. Use pull-request-workflow for remote state and any separately authorized publishing action.

**Inline:** identify reviewed head, path, diff side and line/range. Verify that anchor against the actual PR diff; if the head changed, recheck the claim and anchor. Explain the reachable failure before suggesting a fix. Use a GitHub suggestion block only for an exact contiguous replacement on the new side that stands on its own. For design decisions, multi-file fixes, deletions or uncertain replacements, use prose. Never invent an inline location to fit a valid finding.

**Overall comment:** summarize the scoped conclusion, material blockers, and verification gaps. Put cross-file or unanchorable findings here. When also drafting inline comments, refer to them briefly instead of repeating their full text. Include a ship recommendation only when requested, and distinguish it from confirmed PR merge status.

Return only the requested draft type(s). If a requested inline comment cannot be anchored, label it unanchorable and explain the available alternative; don't silently post it elsewhere. No edits, GitHub submissions or review state changes.
