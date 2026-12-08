import assert from "node:assert/strict";
import test from "node:test";

const { loadExtensions } = await import(`${process.env.PI_MODULE_ROOT}/dist/core/extensions/loader.js`);
const loaded = await loadExtensions([process.env.PI_HAIKU_EXTENSION], process.cwd());
assert.deepEqual(loaded.errors, []);
assert.equal(loaded.extensions.length, 1);
const [handle] = loaded.extensions[0].handlers.get("session_before_compact");

const endpoint = "https://approved.example.test/anthropic";
const key = "work-test-key";
const sol = { provider: "openai-codex", id: "gpt-6.2-sol" };
const message = (content) => ({ role: "user", content, timestamp: 0 });

function fixture(t, { url = endpoint, apiKey = key, model = sol, respond = streamSummary,
  headers = null, log = null } = {}) {
  for (const [name, value] of [
    ["PI_WORK_COMPACTION_ANTHROPIC_URL", url],
    ["PI_WORK_COMPACTION_ANTHROPIC_API_KEY", apiKey],
    ["ANTHROPIC_API_KEY", "unused-personal-test-key"],
    ["ANTHROPIC_AUTH_TOKEN", "unused-personal-test-token"],
    ["ANTHROPIC_BASE_URL", "https://unapproved.example.test"],
    ["ANTHROPIC_CUSTOM_HEADERS", headers],
    ["ANTHROPIC_LOG", log],
  ]) {
    const previous = process.env[name];
    if (value === null) delete process.env[name];
    else process.env[name] = value;
    t.after(() => {
      if (previous === undefined) delete process.env[name];
      else process.env[name] = previous;
    });
  }
  const calls = [];
  t.mock.method(globalThis, "fetch", async (input, init) => {
    const request = new Request(input, init);
    calls.push({
      url: request.url,
      redirect: request.redirect,
      key: request.headers.get("x-api-key"),
      authorization: request.headers.get("authorization"),
      body: await request.json(),
    });
    return respond();
  });
  const warnings = [];
  return {
    calls, warnings,
    event: {
      reason: "threshold", signal: new AbortController().signal, customInstructions: "Keep the decision.",
      preparation: {
        firstKeptEntryId: "kept-entry", tokensBefore: 250_001,
        messagesToSummarize: [message("Test transcript excerpt.")],
        previousSummary: "Prior checkpoint.", turnPrefixMessages: [], isSplitTurn: false,
        fileOps: { read: new Set(), written: new Set(), edited: new Set() },
      },
    },
    ctx: {
      model,
      ui: { notify: (warning) => warnings.push(warning) },
      get modelRegistry() { throw new Error("Work compaction must not use the session's provider registry"); },
    },
  };
}

function streamSummary(stopReason = "end_turn") {
  const events = [
    { type: "message_start", message: {
      id: "msg-test", role: "assistant", type: "message", model: "claude-haiku-5-5", content: [],
      stop_reason: null, usage: { input_tokens: 500, output_tokens: 0 },
    } },
    { type: "content_block_start", index: 0, content_block: { type: "text", text: "" } },
    { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "Work checkpoint." } },
    { type: "content_block_stop", index: 0 },
    { type: "message_delta", delta: { stop_reason: stopReason }, usage: { output_tokens: 100 } },
    { type: "message_stop" },
  ];
  const body = events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join("");
  return new Response(body, { headers: { "content-type": "text/event-stream" } });
}

test("work Sol compaction sends capped Haiku requests only to the pinned API with the work key", async (t) => {
  const { ctx, event, calls, warnings } = fixture(t);
  for (const reason of ["threshold", "manual", "overflow"]) {
    const { compaction } = await handle({ ...event, reason }, ctx);
    assert.match(compaction.summary, /Work checkpoint\./);
    assert.equal(compaction.firstKeptEntryId, "kept-entry");
    assert.equal(compaction.usage.output, 100);
  }
  assert.equal(ctx.model, sol);
  assert.deepEqual(warnings, []);
  assert.equal(calls.length, 3);
  for (const call of calls) {
    const actual = new URL(call.url);
    assert.equal(`${actual.origin}${actual.pathname}`, `${endpoint}/v1/messages`);
    assert.equal(call.redirect, "error");
    assert.equal(call.key, key);
    assert.equal(call.authorization, null);
    assert.equal(call.body.model, "claude-haiku-5-5");
    assert.equal(call.body.max_tokens, 8192);
    assert.equal(call.body.thinking.type, "adaptive");
    assert.equal(call.body.output_config.effort, "low");
    const body = JSON.stringify(call.body);
    assert.doesNotMatch(body, /cache_control/);
    assert.match(body, /Test transcript excerpt\./);
    assert.match(body, /Prior checkpoint\./);
    assert.match(body, /Keep the decision\./);
  }
});

test("work Haiku stays off without the endpoint and key, or on another model", async (t) => {
  for (const overrides of [{ url: null }, { apiKey: null }, { model: { ...sol, provider: "openai" } }]) {
    await t.test(JSON.stringify(overrides), async (sub) => {
      const { ctx, event, calls, warnings } = fixture(sub, overrides);
      assert.equal(await handle(event, ctx), undefined);
      assert.deepEqual(calls, []);
      assert.deepEqual(warnings, []);
    });
  }
});

test("invalid endpoints, OAuth tokens, and unsafe SDK settings fall back without a Haiku request", async (t) => {
  for (const overrides of [
    { url: "http://approved.example.test" },
    { url: "https://user:password@approved.example.test" },
    { url: "https://models.github.ai/inference" },
    { url: "https://models.inference.ai.azure.com/" },
    { url: "https://api.githubcopilot.com/" },
    { apiKey: "sk-ant-oat-test-token" },
    { headers: "Authorization: Bearer unused-personal-test-token" },
    { log: "debug" },
  ]) {
    await t.test(JSON.stringify(overrides), async (sub) => {
      const { ctx, event, calls, warnings } = fixture(sub, overrides);
      assert.equal(await handle(event, ctx), undefined);
      assert.deepEqual(calls, []);
      assert.match(warnings[0], /falling back to Sol/);
    });
  }
});

test("a redirected or truncated Haiku response falls back without saving a partial summary", async (t) => {
  const redirect = () => new Response(null, { status: 307, headers: { location: "https://unapproved.example.test/" } });
  for (const respond of [redirect, () => streamSummary("max_tokens")]) {
    await t.test(respond === redirect ? "redirect" : "truncation", async (sub) => {
      const { ctx, event, calls, warnings } = fixture(sub, { respond });
      assert.equal(await handle(event, ctx), undefined);
      assert.equal(calls.length, 1);
      assert.equal(calls[0].redirect, "error");
      assert.match(warnings[0], /falling back to Sol/);
    });
  }
});
