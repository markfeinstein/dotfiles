import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const root = process.env.PI_MODULE_ROOT;
const { SettingsManager } = await import(`${root}/dist/core/settings-manager.js`);
const { shouldCompact } = await import(`${root}/dist/core/compaction/compaction.js`);
const sol = { provider: "openai-codex", id: "gpt-6.2-sol" };
const other = { ...sol, id: "gpt-6-luna" };

test("Sol compacts above 50% even when its context window changes", () => {
  const compaction = JSON.parse(readFileSync(process.env.PI_COMPACTION_SETTINGS, "utf8"));
  const manager = SettingsManager.inMemory({ compaction });
  const settings = manager.getCompactionSettings(sol);
  assert.equal(settings.thresholdPercent, 50);
  for (const contextWindow of [500_000, 1_050_000]) {
    assert.equal(shouldCompact(contextWindow / 2, contextWindow, settings), false);
    assert.equal(shouldCompact(contextWindow / 2 + 1, contextWindow, settings), true);
  }
  const otherSettings = manager.getCompactionSettings(other);
  assert.equal(otherSettings.thresholdPercent, undefined);
  assert.equal(shouldCompact(500_000 - 16_384, 500_000, otherSettings), false);
  assert.equal(shouldCompact(500_000 - 16_384 + 1, 500_000, otherSettings), true);
});

test("model overrides take precedence without changing the recent-token budget", () => {
  const manager = SettingsManager.inMemory({ compaction: {
    thresholdPercent: 60,
    keepRecentTokens: 32_000,
    modelOverrides: {
      "openai-codex/gpt-6.2-sol": { thresholdPercent: 29, reserveTokens: 5000 },
      "openai-codex/gpt-6-luna": { reserveTokens: 5000 },
    },
  } });
  const settings = manager.getCompactionSettings(sol);
  assert.equal(shouldCompact(29_000, 100_000, settings), false);
  assert.equal(shouldCompact(29_001, 100_000, settings), true);
  assert.equal(settings.keepRecentTokens, 32_000);
  assert.equal(manager.getCompactionSettings(other).thresholdPercent, undefined);
  assert.equal(manager.getCompactionSettings(other).reserveTokens, 5000);
  assert.equal(manager.getCompactionSettings().thresholdPercent, 60);
});

test("disabled auto-compaction stays disabled", () => {
  const settings = SettingsManager.inMemory({ compaction: { enabled: false, thresholdPercent: 50 } })
    .getCompactionSettings();
  assert.equal(shouldCompact(100_000, 100_000, settings), false);
});

test("percentages must be numbers strictly between 0 and 100", () => {
  for (const thresholdPercent of [0, 100, -1, 101, "50", null]) {
    assert.throws(() => SettingsManager.inMemory({ compaction: { thresholdPercent } })
      .getCompactionSettings(), /compaction\.thresholdPercent/);
    assert.throws(() => SettingsManager.inMemory({ compaction: {
      modelOverrides: { "openai-codex/gpt-6.2-sol": { thresholdPercent } },
    } }).getCompactionSettings(sol), /compaction\.modelOverrides.*\.thresholdPercent/);
  }
});
