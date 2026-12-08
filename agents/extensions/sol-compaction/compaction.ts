import { compact } from "@earendil-works/pi-coding-agent";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { Buffer } from "node:buffer";

const provider = "openai-codex";
const solId = "gpt-6.2-sol";
const outputBudget = 8_192;
const contextHeadroom = 8_192;
const timeoutMs = 120_000;
type Stream = ExtensionContext["modelRegistry"]["streamSimple"];
type Target = { model: Parameters<Stream>[0]; stream?: Stream };

export function solCompaction(label: string, resolveTarget: (ctx: ExtensionContext) => Target | undefined) {
  return (pi: ExtensionAPI) => {
    pi.on("session_before_compact", async (event, ctx) => {
      if (ctx.model?.provider !== provider || ctx.model.id !== solId) return;
      if (event.signal.aborted) return { cancel: true };

      try {
        const target = resolveTarget(ctx);
        if (!target) return;

        const { preparation } = event;
        // Pi can make two requests for a split turn. Share the budget in that case.
        const twoRequests = preparation.isSplitTurn && preparation.turnPrefixMessages.length > 0
          && preparation.messagesToSummarize.length > 0;
        const maxTokens = Math.min(twoRequests ? outputBudget / 2 : outputBudget, target.model.maxTokens);
        const signal = AbortSignal.any([event.signal, AbortSignal.timeout(timeoutMs)]);
        const focus = [
          "Keep the checkpoint brief. Remove superseded and routine details, and preserve the current goal, decisions, blockers, and exact details needed to resume.",
          event.customInstructions,
        ].filter(Boolean).join("\n");

        const compaction = await compact(
          preparation, target.model, undefined, undefined, focus, signal, "low",
          async (model, context, options) => {
            signal.throwIfAborted();
            // Estimate the actual serialized prompt, including the prior summary
            // and instructions. Keep headroom for tokenization error and framing.
            const bytes = Buffer.byteLength(JSON.stringify(context), "utf8");
            if (Math.ceil(bytes / 3) + maxTokens + contextHeadroom > model.contextWindow) {
              throw new Error("Compaction prompt may exceed the summary model's context window");
            }
            const capped = { ...options, maxTokens };
            const stream = target.stream
              ? target.stream(model, context, capped)
              : ctx.modelRegistry.streamSimple(model, context, capped);
            const response = await stream.result();
            if (response.stopReason !== "stop" || !response.content.some(
              (block) => block.type === "text" && block.text.trim().length > 0,
            )) {
              throw new Error("The summary model did not return a complete compaction summary");
            }
            return stream;
          },
        );
        if (event.signal.aborted) return { cancel: true };
        return { compaction };
      } catch {
        if (event.signal.aborted) return { cancel: true };
        // No partial checkpoint: let Pi retry with the session's Sol model.
        ctx.ui.notify(`${label} couldn't compact this session; falling back to Sol.`, "warning");
        return;
      }
    });
  };
}
