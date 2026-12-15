# Pi compaction

`dotfiles.pi.groundedCompaction.enable` installs the pinned
[`pi-grounded-compaction`](https://www.npmjs.com/package/pi-grounded-compaction)
package (0.3.8, unpacked from its npm tarball without install scripts). It
replaces Pi's compaction summarizer for every session, whatever the session's
model, and writes `groundedCompaction.config` as the extension's
`config.json`. Both profiles enable it with their own model presets:

| Profile | Summary model | Requests too large for it |
| --- | --- | --- |
| Personal | `openai-codex/gpt-6-luna`, low thinking | `openai-codex/gpt-6.2-sol`, medium |
| Work, with the Claude bridge | `claude-bridge/claude-haiku-5-5`, low thinking | `google-vertex/gemini-4-neon`, medium |
| Work, without the bridge | `google-vertex/gemini-4-neon`, medium thinking | none |

Personal sessions stay on OpenAI, and work sessions on Claude or Gemini. A
preset whose model can't be resolved or authenticated falls back to the
session's own model, so a work session running an OpenAI model would then
compact with it. Profiles set the presets with `lib.mkDefault`, so a downstream
profile can replace them:

```nix
dotfiles.pi.groundedCompaction.config = {
  defaultPreset = "haiku";
  presets.haiku = { model = "claude-bridge/claude-haiku-5-5"; thinkingLevel = "low"; };
};
```

Shared settings, which `groundedCompaction.config` can override:

- `verbatimUserMessageTokens = 20000`: earlier user messages are appended to
  each summary word for word, with entry IDs and UTC times. Long ones may be
  shortened; their full text is kept beside the session in
  `<sessionId>.verbatim/`.
- `includeFilesTouched = "writer"`: the summarizer gets a list of every file the
  session read or changed, including through shell commands.
- `toolResultChars = 2000`: the summarizer sees the first 2,000 characters of
  each tool result, as Pi's own compaction does. Raise it when sessions depend
  on long tool output.
- Required-reading enforcement is off.

Branch summaries from `/tree` still use the session's model. `/compact -p
<preset>` picks a preset for one compaction, and `-p current` uses the
session's model. Each compaction entry records the model that wrote it in
`details.model`.

The extension owns the compaction result, so no other extension may return
one; the `pi-compaction` check fails if a profile installs another
`*-compaction` extension. Sol still starts compaction above 50% of its context
window (`compaction.modelOverrides`).

## Package notes

The package unpacks the npm tarball without installing dependencies; Pi's
import aliases supply `pi-ai` and `pi-coding-agent` at load time. Since 0.3.10
the extension imports only aliased entry points, so it needs no link to Pi's
`node_modules`. If a later release imports an unaliased subpath, the
`pi-compaction` check fails to load it.

`checks.<system>.pi-compaction` loads the packaged extension in Pi for the
personal and both work configurations, parses each `config.json` with the
extension's own parser, and checks each profile's providers and that the
larger-context model really has a larger window. It does not make a model call.
