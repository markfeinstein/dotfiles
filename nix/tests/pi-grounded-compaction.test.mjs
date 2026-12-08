import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import test from "node:test";

const root = process.env.PI_MODULE_ROOT;
const extensionDir = (pkg) => path.join(pkg, "extensions", "grounded-compaction");
const rawConfig = (pkg) => JSON.parse(readFileSync(path.join(extensionDir(pkg), "config.json"), "utf8"));

function builtinModel(provider, id) {
  const file = path.join(root, "node_modules/@earendil-works/pi-ai/dist/providers/data", `${provider}.json`);
  let found;
  const walk = (value) => {
    if (found || value === null || typeof value !== "object") return;
    if (!Array.isArray(value) && value.id === id && typeof value.contextWindow === "number") {
      found = value;
      return;
    }
    for (const child of Object.values(value)) walk(child);
  };
  walk(JSON.parse(readFileSync(file, "utf8")));
  assert.ok(found, `${provider}/${id} is not a built-in Pi model`);
  return found;
}

// Loads the packaged extension and its own config parser inside Pi, so Pi's
// import aliases apply. Returns the parsed config, or throws on a load error.
function loadInPi(pkg) {
  const dir = mkdtempSync(path.join(tmpdir(), "grounded-"));
  const out = path.join(dir, "config.json");
  const probe = path.join(dir, "probe.ts");
  writeFileSync(probe, [
    `import { writeFileSync } from "node:fs";`,
    `import { loadConfig } from ${JSON.stringify(path.join(extensionDir(pkg), "configuration.ts"))};`,
    `export default async function () {`,
    `  writeFileSync(${JSON.stringify(out)}, JSON.stringify(await loadConfig()));`,
    `}`,
  ].join("\n"));
  const result = spawnSync(process.env.PI_BIN, [
    "--no-session",
    "-e", path.join(extensionDir(pkg), "index.ts"),
    "-e", probe,
    "--list-models",
  ], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], env: { ...process.env, PI_OFFLINE: "1" } });
  assert.equal(result.error, undefined);
  assert.doesNotMatch(`${result.stdout}\n${result.stderr}`, /Failed to load extension/);
  return JSON.parse(readFileSync(out, "utf8"));
}

function presetProviders(config) {
  return Object.values(config.presets).map(({ model }) => model.split("/")[0]);
}

for (const [name, pkg] of Object.entries({
  personal: process.env.PI_GROUNDED_PERSONAL,
  work: process.env.PI_GROUNDED_WORK,
  "work with the Claude bridge": process.env.PI_GROUNDED_WORK_BRIDGE,
})) {
  test(`${name}: the extension loads in Pi and accepts its config`, () => {
    const config = loadInPi(pkg);
    assert.equal(config.toolResultChars, 2000);
    assert.equal(config.verbatimUserMessageTokens, 20000);
    assert.equal(config.enforceCompactionMandatoryReading, false);
    assert.ok(config.presets[config.defaultPreset], "defaultPreset names a preset");
    if (config.largeContextPreset) assert.ok(config.presets[config.largeContextPreset]);
  });
}

test("personal sessions compact with OpenAI only, rerouting to a larger window", () => {
  const config = rawConfig(process.env.PI_GROUNDED_PERSONAL);
  assert.deepEqual([...new Set(presetProviders(config))], ["openai-codex"]);
  const [, small] = config.presets[config.defaultPreset].model.split("/");
  const [, large] = config.presets[config.largeContextPreset].model.split("/");
  assert.equal(small, "gpt-6-luna");
  assert.ok(builtinModel("openai-codex", large).contextWindow > builtinModel("openai-codex", small).contextWindow);
});

test("work sessions compact with Gemini when the Claude bridge is off", () => {
  const config = rawConfig(process.env.PI_GROUNDED_WORK);
  assert.deepEqual([...new Set(presetProviders(config))], ["google-vertex"]);
  assert.equal(config.largeContextPreset, undefined);
  builtinModel("google-vertex", config.presets[config.defaultPreset].model.split("/")[1]);
});

test("work sessions compact with Haiku through the bridge, rerouting to Gemini", () => {
  const config = rawConfig(process.env.PI_GROUNDED_WORK_BRIDGE);
  for (const provider of presetProviders(config)) {
    assert.ok(["claude-bridge", "google-vertex"].includes(provider), provider);
  }
  assert.equal(config.presets[config.defaultPreset].model, "claude-bridge/claude-haiku-5-5");
  const [provider, id] = config.presets[config.largeContextPreset].model.split("/");
  assert.equal(provider, "google-vertex");
  // pi-claude-bridge registers Haiku 5.5 with a 1,000,000-token window.
  assert.ok(builtinModel(provider, id).contextWindow > 1_000_000);
});
