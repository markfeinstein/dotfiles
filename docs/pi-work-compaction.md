# Pi work compaction

The work profile installs a local extension for `openai-codex/gpt-6.2-sol`.
It uses Claude Haiku 5.5 for automatic compaction and `/compact` without
changing the conversation model. Sol still auto-compacts above 50% of its
active context window. Haiku is asked for a short checkpoint at low effort,
with an 8,192-token output budget shared across both requests if a turn is split.
If Haiku is not configured or fails, Pi uses ordinary Sol compaction.

## Enable the Haiku route

Provide both variables in the **work Pi process's environment**:

- `PI_WORK_COMPACTION_ANTHROPIC_URL`: the organization-approved HTTPS
  Anthropic Messages API base URL (without the trailing `/v1/messages`).
  Use `https://api.anthropic.com` only if your organization has approved the
  direct Anthropic API for this data.
- `PI_WORK_COMPACTION_ANTHROPIC_API_KEY`: a work API key for that endpoint,
  injected by your approved secret manager. Do not put it in Nix, Git,
  shell history, or Pi settings. Pi's general Anthropic login is not needed.

The endpoint receives the transcript excerpt and any previous checkpoint
that Pi asks Haiku to summarize. The extension will not use GitHub
Models/Copilot, Claude Code, or a personal login as an alternate route.
It checks the actual Messages URL and rejects redirects. With either
variable absent, it makes no Haiku request. Leave `ANTHROPIC_CUSTOM_HEADERS`
and Anthropic SDK debug logging unset in the work Pi process so shared headers
and transcript logging don't apply. The personal profile uses Luna and does
not read either work variable.

After activating the work profile, open a new Sol session with non-sensitive
test content and run `/compact`. Check that the approved endpoint received the
Haiku request and Pi still shows Sol. Clear either environment variable and
restart Pi to use default Sol compaction again.
