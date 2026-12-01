---
name: skill-creator
description: OpenCode-specific routing for skill creation and evaluation.
metadata:
  opencode/autoinvoke: false
---

# Skill creation in OpenCode

Load `agent-skill-engineering` for creating, reviewing, improving, or evaluating
skills. Its review boundary and evaluation guidance apply in this harness.
Do not pass an OpenCode session's model ID to a Claude-only CLI or assume the
Claude-specific synced workflow is available here. Use an evaluation runner
that supports the actual harness and model, or report the cell as untested.
