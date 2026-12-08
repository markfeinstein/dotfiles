import assert from "node:assert/strict";
import test from "node:test";

const { loadExtensions } = await import(`${process.env.PI_MODULE_ROOT}/dist/core/extensions/loader.js`);
const loaded = await loadExtensions([process.env.PI_LUNA_EXTENSION], process.cwd());
assert.deepEqual(loaded.errors, []);
assert.equal(loaded.extensions.length, 1);
const [handle] = loaded.extensions[0].handlers.get("session_before_compact");

const sol = { provider: "openai-codex", id: "gpt-6.2-sol" };
const luna = {
  ...sol, id: "gpt-6-luna", api: "openai-codex-responses", reasoning: true,
  contextWindow: 272_000, maxTokens: 128_000,
};
const usage = {
  input: 500, output: 100, cacheRead: 0, cacheWrite: 0, totalTokens: 600,
  cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 },
};
const summary = {
  stopReason: "stop", content: [{ type: "text", text: "A concise checkpoint." }], usage,
};
const message = (content) => ({ role: "user", content, timestamp: 0 });

function fixture() {
  const controller = new AbortController();
  const calls = [];
  const warnings = [];
  return {
    controller, calls, warnings,
    event: {
      reason: "manual", signal: controller.signal, customInstructions: "Focus on the latest decision.",
      preparation: {
        firstKeptEntryId: "kept-entry", tokensBefore: 250_001,
        messagesToSummarize: [message("New decision to summarize.")],
        previousSummary: "Earlier decision to retain.",
        turnPrefixMessages: [], isSplitTurn: false,
        fileOps: { read: new Set(["README.md"]), written: new Set(), edited: new Set() },
      },
    },
    ctx: {
      model: sol,
      ui: { notify: (warning) => warnings.push(warning) },
      modelRegistry: {
        find(provider, id) {
          assert.equal(`${provider}/${id}`, "openai-codex/gpt-6-luna");
          return { ...luna };
        },
        streamSimple(model, context, options) {
          calls.push({ model, context, options });
          return { result: async () => summary };
        },
      },
    },
  };
}

test("personal Sol routes manual and automatic compaction to Luna with an 8K cap", async () => {
  for (const reason of ["manual", "threshold", "overflow"]) {
    const { event, ctx, calls } = fixture();
    event.reason = reason;
    const { compaction } = await handle(event, ctx);
    assert.equal(ctx.model, sol);
    assert.equal(calls.length, 1);
    const { model, context, options } = calls[0];
    assert.deepEqual(model, luna);
    assert.equal(options.maxTokens, 8192);
    assert.equal(options.reasoning, "low");
    assert.equal(options.cacheRetention, "none");
    const prompt = JSON.stringify(context);
    assert.match(prompt, /New decision to summarize/);
    assert.match(prompt, /Earlier decision to retain/);
    assert.match(prompt, /Focus on the latest decision/);
    assert.equal(compaction.firstKeptEntryId, "kept-entry");
    assert.equal(compaction.tokensBefore, 250_001);
    assert.deepEqual(compaction.usage, usage);
    assert.match(compaction.summary, /A concise checkpoint\.[\s\S]*<read-files>\nREADME.md\n<\/read-files>/);
  }
});

test("Pi retains split-turn context and both requests share the Luna output budget", async () => {
  const { event, ctx, calls } = fixture();
  event.preparation.isSplitTurn = true;
  event.preparation.turnPrefixMessages = [message("In-progress turn prefix.")];
  const { compaction } = await handle(event, ctx);
  assert.deepEqual(calls.map(({ options }) => options.maxTokens), [4096, 4096]);
  assert.match(JSON.stringify(calls[1].context), /In-progress turn prefix/);
  assert.match(compaction.summary, /Turn Context \(split turn\)/);
  assert.equal(compaction.usage.output, 200);
});

test("other models, missing Luna, and oversized prompts leave default compaction in place", async () => {
  const other = fixture();
  other.ctx.model = { ...sol, provider: "openai" };
  other.ctx.modelRegistry.find = () => assert.fail("non-Sol session looked up Luna");
  assert.equal(await handle(other.event, other.ctx), undefined);

  const unavailable = fixture();
  unavailable.ctx.modelRegistry.find = () => undefined;
  assert.equal(await handle(unavailable.event, unavailable.ctx), undefined);

  const oversized = fixture();
  oversized.event.preparation.previousSummary = "x".repeat(3 * luna.contextWindow);
  assert.equal(await handle(oversized.event, oversized.ctx), undefined);
  assert.equal(oversized.calls.length, 0);
  assert.match(oversized.warnings[0], /falling back to Sol/);
});

test("failed, truncated, or empty Luna summaries are not saved", async () => {
  for (const response of [
    { ...summary, stopReason: "length" },
    { ...summary, stopReason: "error" },
    { ...summary, content: [{ type: "text", text: " " }] },
  ]) {
    const { event, ctx, warnings } = fixture();
    ctx.modelRegistry.streamSimple = () => ({ result: async () => response });
    assert.equal(await handle(event, ctx), undefined);
    assert.match(warnings[0], /falling back to Sol/);
  }
});

test("cancellation aborts Luna and never falls through to Sol", async () => {
  const { controller, event, ctx, warnings } = fixture();
  ctx.modelRegistry.streamSimple = (_model, _context, { signal }) => ({ result: async () => {
    controller.abort();
    assert.equal(signal.aborted, true);
    signal.throwIfAborted();
  } });
  assert.deepEqual(await handle(event, ctx), { cancel: true });
  assert.deepEqual(warnings, []);
});
