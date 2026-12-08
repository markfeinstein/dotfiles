import { builtinModels } from "@earendil-works/pi-ai/providers/all";
import { solCompaction } from "./compaction";

const workModels = builtinModels();

export default solCompaction("Haiku", () => {
  const endpoint = process.env.PI_WORK_COMPACTION_ANTHROPIC_URL?.trim();
  const apiKey = process.env.PI_WORK_COMPACTION_ANTHROPIC_API_KEY?.trim();
  if (!endpoint || !apiKey) return;
  if (apiKey.includes("sk-ant-oat")) throw new Error("Work compaction requires an API key, not an OAuth token");
  // The SDK reads these directly from the process, outside Pi's auth resolver.
  if (process.env.ANTHROPIC_CUSTOM_HEADERS || process.env.ANTHROPIC_LOG?.toLowerCase() === "debug") {
    throw new Error("Do not use shared Anthropic headers or SDK debug logging for work compaction");
  }

  const base = new URL(endpoint);
  if (base.protocol !== "https:" || base.username || base.password || base.search || base.hash) {
    throw new Error("Use an approved HTTPS Anthropic Messages API base URL without credentials or query parameters");
  }
  if (/(^|\.)(github\.(com|ai)|githubcopilot\.com|githubusercontent\.com|models\.inference\.ai\.azure\.com)\.?$/i.test(base.hostname)) {
    throw new Error("Do not route work compaction through GitHub");
  }

  const baseUrl = base.href.replace(/\/+$/, "");
  const messagesUrl = new URL(`${baseUrl}/v1/messages`);
  const approvedFetch: typeof fetch = (input, init) => {
    const requestUrl = new URL(input instanceof Request ? input.url : input);
    // Check the effective destination, not just the configured model. Never follow a redirect with a transcript.
    if (requestUrl.origin !== messagesUrl.origin || requestUrl.pathname !== messagesUrl.pathname ||
        requestUrl.username || requestUrl.password ||
        (requestUrl.search !== "" && requestUrl.search !== "?beta=true")) {
      throw new Error("Work compaction request did not match the approved endpoint");
    }
    return fetch(input, { ...init, redirect: "error" });
  };

  return {
    // Do not inherit Pi's Anthropic credentials, headers, or provider overrides.
    stream: (model, context, options) =>
      workModels.streamSimple(model, context, { ...options, apiKey, fetch: approvedFetch }),
    model: {
      id: "claude-haiku-5-5",
      name: "Claude Haiku 5.5",
      provider: "anthropic",
      api: "anthropic-messages",
      baseUrl,
      reasoning: true,
      input: ["text", "image"],
      contextWindow: 1_000_000,
      maxTokens: 128_000,
      compat: { forceAdaptiveThinking: true },
      // Estimates use the >100K prompt tier; the gateway's pricing may differ.
      cost: { input: 0.5, output: 2.5, cacheRead: 0.05, cacheWrite: 0.625 },
    },
  };
});
