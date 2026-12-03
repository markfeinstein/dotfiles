// Loader and source checks, not model-behavior evaluations.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawn, spawnSync } = require("node:child_process");
const { once } = require("node:events");
const { setTimeout: delay } = require("node:timers/promises");

const root = path.join(__dirname, "..");
const source = path.join(root, "agents/opencode/skills");

test("human-writing keeps useful technical detail and optional next steps", () => {
  const text = fs.readFileSync(path.join(root, "agents/skills/human-writing/SKILL.md"), "utf8");
  assert.match(text, /technical accuracy win/);
  assert.match(text, /completed\s+update can end with its result/);
  assert.match(text, /Preserve exact identifiers, commands, and code formatting/);
});

test("OpenCode chooses managed overrides over builtin and Claude skills", {
  skip: process.env.OPENCODE_BIN ? false : "set OPENCODE_BIN to the OpenCode v2 executable",
  timeout: 60000,
}, async () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "opencode-skills-"));
  let server;
  try {
    const config = path.join(tmp, "config");
    const skills = path.join(config, "opencode", "skills");
    fs.mkdirSync(skills, { recursive: true });
    fs.cpSync(source, skills, { recursive: true });
    const claude = path.join(tmp, ".claude", "skills", "skill-creator");
    fs.mkdirSync(claude, { recursive: true });
    fs.writeFileSync(path.join(claude, "SKILL.md"),
      "---\nname: skill-creator\ndescription: Claude fixture\n---\nClaude fixture\n");
    const env = {
      ...process.env, HOME: tmp, XDG_CONFIG_HOME: config,
      XDG_DATA_HOME: path.join(tmp, "data"), XDG_STATE_HOME: path.join(tmp, "state"),
      XDG_CACHE_HOME: path.join(tmp, "cache"), OPENCODE_PASSWORD: "EXAMPLE_TOKEN",
    };
    delete env.OPENCODE_SESSION_ID;
    server = spawn(process.env.OPENCODE_BIN,
      ["serve", "--hostname", "127.0.0.1", "--port", "0"],
      { cwd: tmp, env, stdio: ["ignore", "pipe", "pipe"] });
    const [chunk] = await once(server.stdout, "data");
    const url = chunk.toString().match(/server listening on (http:\/\/127\.0\.0\.1:\d+)/)?.[1];
    assert.ok(url, "server did not report its URL");
    const api = (...args) => {
      const result = spawnSync(process.env.OPENCODE_BIN,
        ["api", "--server", url, ...args], { cwd: tmp, env, encoding: "utf8", timeout: 15000 });
      assert.equal(result.status, 0, result.stderr);
      return JSON.parse(result.stdout);
    };
    api("get", "/api/config");
    await delay(2000);
    const registry = api("get", "/api/skill").data;
    const opencode = registry.find((item) => item.id === "opencode");
    const creator = registry.find((item) => item.id === "skill-creator");
    assert.ok(opencode?.path.startsWith(skills), "builtin OpenCode skill was not overridden");
    assert.match(opencode.content, /V2 documentation at <https:\/\/opencode\.ai\/docs\/> is authoritative/);
    assert.ok(creator?.path.startsWith(skills), "Claude skill was not overridden");
    assert.match(creator.content, /agent-skill-engineering/);
  } finally {
    if (server && server.exitCode === null) {
      server.kill("SIGTERM");
      await once(server, "exit");
    }
    fs.rmSync(tmp, { recursive: true });
  }
});
