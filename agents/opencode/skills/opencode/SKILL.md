---
name: OpenCode
description: Use for OpenCode configuration, skills, agents, tools, providers, models, CLI, TUI, plugins, SDK, API, migration, and troubleshooting.
---

# OpenCode

Answer for OpenCode V2 unless the user explicitly asks about V1. The current
V2 documentation at <https://opencode.ai/docs/> is authoritative. Fetch the
relevant page before answering or changing version-sensitive behavior; do not
infer V2 behavior from legacy documentation or from a schema that also accepts
deprecated fields. When current documentation is unclear, say so.

This local router overrides the built-in skill to correct its contradictory
documentation instruction. Keep it short and consult the live topic page rather
than copying version-sensitive configuration examples into this file.

## Topic router

| Topic | Documentation |
| --- | --- |
| Configuration and precedence | <https://opencode.ai/docs/config> |
| Skills and discovery | <https://opencode.ai/docs/skills> |
| Agents and permissions | <https://opencode.ai/docs/agents> |
| Models and variants | <https://opencode.ai/docs/models> |
| Commands | <https://opencode.ai/docs/commands> |
| CLI and terminal settings | <https://opencode.ai/docs/cli> and <https://opencode.ai/docs/cli/config> |
| Keybindings | <https://opencode.ai/docs/cli/keybinds> |
| MCP servers | <https://opencode.ai/docs/mcp-servers> |
| Migration from V1 | <https://opencode.ai/docs/migrate-v1> |
| Plugins | <https://opencode.ai/docs/build/plugins> |
| API, SDK, or clients | <https://opencode.ai/docs/api>, <https://opencode.ai/docs/build/sdk>, or <https://opencode.ai/docs/build/client> |
| Troubleshooting | <https://opencode.ai/docs/troubleshooting> |

Follow relevant links from the topic page when the task requires them. Consult
V1 material only for an explicit legacy request or as migration input; use V2
for the resulting configuration unless the user asks otherwise.

## Operational boundaries

- Discover exact model IDs and variants from the current catalog. A selected
  session model, agent model, and command model can have different precedence.
- Keep terminal-only settings in `cli.json` and server/project settings in
  `opencode.json(c)`. Preserve unrelated configuration and use its managed
  source when the active file is generated.
- Prefer available OpenCode tools for its service and API; otherwise use the
  documented `opencode api` command. Do not guess endpoints or tool contracts.
- Do not authenticate, restart the service, or delete state merely to apply
  configuration. Explain any separate authorization or recovery needed.
- For MCP OAuth, use the user-facing sign-in flow; never expose credentials.
- For repository changes, follow `repository-workflow` and applicable project
  instructions. Loading a skill grants no permission for side effects.
