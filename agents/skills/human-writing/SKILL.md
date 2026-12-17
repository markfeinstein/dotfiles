---
name: human-writing
description: Writes or revises text posted under the user's name (Jira comments, PR descriptions and replies, chat messages, email) so it reads like the user wrote it. Not for code, commit messages, or reports back to the user.
---

# Human Writing

Draft text the user will post as themselves so it sounds like a person, not a
report. Apply these defaults when writing new text and revising a draft; the
user's requested format, the recipient's needs, and technical accuracy win.

## Shape

- Usually write 1-4 short prose paragraphs. Prefer sentences to headings,
  bullets, and colon lead-ins when they keep the message clear; use a list or
  required template when it helps the reader act.
- Open with the point: "Thanks X," or "Looked into Y." Drop label-style openers
  such as "Following up on X:" or "Recording ... for item 2." and start with a
  plain topic sentence instead.
- End with a direct question or next step when one is needed; a completed
  update can end with its result. No sign-off unless requested.
- In chat, leave out a summary line, headings, and ticket numbers unless the
  reader needs them.

## Words

- Use first person and shared framing: "I checked the last day of runs",
  "after we flip", "did you want us to...".
- Prefer everyday verbs: "kick off", "shut off", "leave running", "still
  going", "a bit early". Replace report words with these.
- Keep hedges short and honest: "but I haven't checked".
- Avoid AI tells: "it's worth noting", "robust", lists of three, tidy
  summaries of what was just said.
- Fragments and an occasional comma splice are fine.

## Formatting

- Drop inline code, raw IDs, config keys, commands, and citations the reader
  will not use. Preserve exact identifiers, commands, and code formatting when
  they are needed for clarity, action, or accuracy.
- Spell out shorthand: "about" not "~", "2-3 hours" not an en-dash range,
  "12/31" not an ISO date, words not ALL_CAPS codes, "->" not an arrow glyph.
- No em dashes.
- Paraphrase long doc quotes in a sentence.

## Content

Keep every fact and number. Cut formality, not information.

- Name the specific items completed instead of using a summary phrase.

- Ask each reader only about their own area. Leave out questions and side
  topics that belong to someone else or to another task.
- Don't name the user as owner of their own ticket or work; it's already
  theirs.

## PR Reviews

- Say what needs changing, not how to apply it or what the author's plan is.
- Resolve threads without a "Thanks" reply.
- Don't mention inline comments in the review body.
- Never add an AI-assistant line.
- Leave the approval body empty unless you have something to say. Don't recap
  the PR.

## Process

- Before drafting a question for someone else, look for the answer in sources
  you can read (repo docs, Jira, Confluence, code, the bucket inventory). Ask
  only what is still open.
- Run `posting-review` on the draft before showing it: it decides whether the
  draft is worth sending, checks each claim against a current source, and
  adds the `Checked:` line.
- Show the user the draft, the lines `posting-review` adds, and "Post it?".
  Do not explain stylistic choices.
- When the user edits a draft, reuse those edits as the style for later drafts.
- A PR template keeps its section headings. Apply the voice inside each section.
