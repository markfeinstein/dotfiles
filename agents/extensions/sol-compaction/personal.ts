import { solCompaction } from "./compaction";

export default solCompaction("Luna", (ctx) => {
  const model = ctx.modelRegistry.find("openai-codex", "gpt-6-luna");
  if (!model || model.api !== "openai-codex-responses") return;
  if (model.compat && "supportsMaxOutputTokens" in model.compat &&
      model.compat.supportsMaxOutputTokens === false) return;
  return { model };
});
