import { test } from "node:test";
import assert from "node:assert/strict";
import { answerForm, questionFields, bridge } from "../opencode/rex-questions/bridge.mjs";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { mkdtempSync, mkdirSync, writeFileSync, rmSync, chmodSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { setTimeout as delay } from "node:timers/promises";

const field = (index, type = "string") => ({
  key: `q${index}`, title: "Choice", description: "Which approach?", type, custom: true,
  options: [
    { value: "First", label: "First", description: "The first approach" },
    { value: "Second", label: "Second", description: "The second approach" },
  ],
});
const form = (fields = [field(0)]) => ({
  id: "frm_example", sessionID: "ses_example", title: "Questions",
  metadata: { kind: "question", tool: { messageID: "msg_example", id: "call_example" } },
  fields,
});
const run = (f, results) => answerForm(f, async () => results.shift(), new AbortController().signal);

test("maps multiple question answers including typed and multi-select answers", async () => {
  const output = await run(form([field(0), field(1, "multiselect")]), [
    { status: "answered", answer: "custom answer", other: true },
    { status: "answered", answer: ["0", "1"] },
  ]);
  assert.deepEqual(output, { status: "answered", answer: { q0: "custom answer", q1: ["First", "Second"] } });
});

test("supports free text together with multiple selections", async () => {
  const output = await run(form([field(0, "multiselect")]), [
    { status: "answered", answer: ["0", "other"] }, { status: "answered", answer: "Other" },
  ]);
  assert.deepEqual(output.answer, { q0: ["First", "Other"] });
});

test("rejects non-question, unsupported and malformed forms", () => {
  assert.equal(questionFields({ ...form(), metadata: { kind: "auth" } }), null);
  assert.equal(questionFields(form([{ ...field(0), hidden: true }])), null);
  assert.equal(questionFields(form([{ ...field(0), options: [field(0).options[0], field(0).options[0]] }])), null);
  assert.ok(questionFields(form([{ ...field(0), description: "Long text " + "x".repeat(100) }])));
});

test("cancellation and missing clients never become answers", async () => {
  assert.deepEqual(await run(form(), [{ status: "cancelled" }]), { status: "cancelled" });
  assert.deepEqual(await run(form(), [{ status: "timeout" }]), { status: "timeout" });
  assert.equal((await run(form(), [{ status: "answered", answer: "unlisted" }])).status, "unsupported");
});

test("single selections and free-text-only questions map to OpenCode values", async () => {
  assert.deepEqual((await run(form(), [{ status: "answered", answer: "1" }])).answer, { q0: "Second" });
  assert.deepEqual((await run(form([{ ...field(0), options: [] }]), [
    { status: "answered", answer: "free text" },
  ])).answer, { q0: "free text" });
});

test("a Rex timeout leaves the form pending; dismissal cancels without approval", async () => {
  for (const [status, expected] of [["timeout", []], ["no_client", []], ["cancelled", ["cancel"]]]) {
    const listeners = new Map();
    const actions = [];
    const ctx = {
      data: { on: (type, callback) => { listeners.set(type, callback); return () => listeners.delete(type); } },
      client: { session: { form: {
        get: async () => ({ state: { status: "pending" } }),
        reply: async () => actions.push("reply"), cancel: async () => actions.push("cancel"),
      } } },
    };
    const stop = bridge(ctx, async () => ({ acquired: true }), async () => ({ status }));
    listeners.get("form.created")({ data: { form: form() } });
    await new Promise((resolve) => setImmediate(resolve));
    assert.deepEqual(actions, expected, status);
    stop();
  }
});

test("an unsuccessful claim or already-settled question never opens Rex", async () => {
  for (const [acquired, status] of [[false, "pending"], [true, "answered"]]) {
    const listeners = new Map();
    let asked = false;
    const ctx = {
      data: { on: (type, callback) => { listeners.set(type, callback); return () => listeners.delete(type); } },
      client: { session: { form: { get: async () => ({ state: { status } }) } } },
    };
    const stop = bridge(ctx, async () => ({ acquired }), async () => { asked = true; });
    listeners.get("form.created")({ data: { form: form() } });
    await new Promise((resolve) => setImmediate(resolve));
    assert.equal(asked, false);
    stop();
  }
});

test("a competing reply stops Rex and prevents a stale reply", async () => {
  let send;
  let release;
  const listeners = new Map();
  const api = {
    data: { on: (type, callback) => { listeners.set(type, callback); return () => listeners.delete(type); } },
    client: { session: { form: {
      get: async () => ({ state: { status: "pending" } }),
      reply: async () => { send = true; }, cancel: async () => { send = true; },
    } } },
  };
  const stop = bridge(api, async () => ({ acquired: true }), (_args, signal) => new Promise((resolve) => {
    release = () => resolve({ status: "answered", answer: "0" });
    signal.addEventListener("abort", () => resolve({ status: "unavailable" }));
  }));
  listeners.get("form.created")({ data: { form: form() } });
  await new Promise((resolve) => setImmediate(resolve));
  listeners.get("form.replied")({ data: { id: "frm_example" } });
  await new Promise((resolve) => setImmediate(resolve));
  release();
  await new Promise((resolve) => setImmediate(resolve));
  stop();
  assert.equal(send, undefined);
});

test("two real OpenCode TUIs answer one synthetic question through Rex once", {
  skip: !process.env.OPENCODE_BIN, timeout: 40000,
}, async () => {
  const tmp = mkdtempSync(join(tmpdir(), "rex-question-test-"));
  let server;
  const clients = [];
  let clientOutput = "";
  let errors = "";
  try {
    const config = join(tmp, "config", "opencode");
    mkdirSync(config, { recursive: true });
    writeFileSync(join(config, "opencode.json"), JSON.stringify({
      plugins: [process.env.REX_PLUGIN_DIR || resolve("opencode/rex-questions")],
    }));
    const rex = join(tmp, "rex");
    writeFileSync(rex, '#!/bin/sh\nprintf x >> "$HOME/asked"\ncat >/dev/null\nsleep 0.3\nprintf \'{"status":"answered","answer":"0"}\'\n');
    chmodSync(rex, 0o700);
    const env = {
      HOME: tmp, PATH: `${tmp}:/usr/bin:/bin`, XDG_CONFIG_HOME: join(tmp, "config"),
      XDG_DATA_HOME: join(tmp, "data"), XDG_STATE_HOME: join(tmp, "state"),
      XDG_CACHE_HOME: join(tmp, "cache"), OPENCODE_PASSWORD: "EXAMPLE_TOKEN",
      OPENCODE_DISABLE_MODELS_FETCH: "true",
    };
    server = spawn(process.env.OPENCODE_BIN, ["serve", "--hostname", "127.0.0.1", "--port", "0"],
      { cwd: tmp, env, stdio: ["ignore", "pipe", "pipe"] });
    server.stderr.on("data", (chunk) => { errors += chunk.toString(); });
    const [chunk] = await once(server.stdout, "data");
    const url = chunk.toString().match(/server listening on (http:\/\/127\.0\.0\.1:\d+)/)?.[1];
    assert.ok(url, "server did not report its URL");
    const api = (method, path, body) => {
      const args = ["api", "--server", url, method, path];
      if (body !== undefined) args.push("--data", JSON.stringify(body));
      const result = spawnSync(process.env.OPENCODE_BIN, args, { cwd: tmp, env, encoding: "utf8", timeout: 10000 });
      assert.equal(result.status, 0, result.stderr);
      return result.stdout.trim() ? JSON.parse(result.stdout) : null;
    };
    const session = api("post", "/api/session", { title: "Synthetic test" }).data;
    api("get", "/api/config");
    await delay(1000);
    const plugins = api("get", "/api/plugin");
    assert.ok(plugins.data.some((plugin) => plugin.id === "rex.questions" && plugin.state.status === "active"));
    for (let i = 0; i < 2; i++) {
      const client = spawn("/usr/bin/python3", [
        "-c", `import os,pty,sys,select,signal,fcntl,termios,struct
pid,fd=pty.fork()
if pid==0: os.execv(sys.argv[1],sys.argv[1:])
fcntl.ioctl(fd,termios.TIOCSWINSZ,struct.pack("HHHH",30,120,0,0))
def stop(*args):
    try: os.kill(pid,signal.SIGTERM)
    except ProcessLookupError: pass
    sys.exit(0)
signal.signal(signal.SIGTERM,stop)
while True:
    ready,_,_=select.select([fd],[],[],1)
    if ready:
        try: data=os.read(fd,65536)
        except OSError: break
        if not data: break
        os.write(1,data)
    if os.waitpid(pid,os.WNOHANG)[0]: break
`, process.env.OPENCODE_BIN, "--server", url, "--session", session.id,
      ], {
        cwd: tmp, env: { ...env, TERM: "xterm-256color", REX_BLOCK: "block:synthetic" },
        stdio: ["pipe", "pipe", "pipe"], detached: true,
      });
      client.stdout.on("data", (chunk) => { clientOutput = (clientOutput + chunk.toString()).slice(-16000); });
      client.stderr.on("data", (chunk) => { clientOutput = (clientOutput + chunk.toString()).slice(-16000); });
      clients.push(client);
    }
    await delay(3000);
    const created = api("post", `/api/session/${session.id}/form`, {
      title: "Questions", metadata: form().metadata, fields: [field(0)],
    }).data;
    assert.ok(questionFields(created), JSON.stringify(created));
    let state;
    for (let i = 0; i < 40; i++) {
      await delay(100);
      state = api("get", `/api/session/${session.id}/form/${created.id}`).data.state;
      if (state.status !== "pending") break;
    }
    assert.deepEqual(state, { status: "answered", answer: { q0: "First" } }, errors + clientOutput);
    assert.equal(readFileSync(join(tmp, "asked"), "utf8"), "x");
  } finally {
    for (const client of clients) {
      if (client.exitCode !== null) continue;
      try { process.kill(-client.pid, "SIGTERM"); } catch {}
      await once(client, "exit").catch(() => {});
    }
    if (server && server.exitCode === null) {
      server.kill("SIGTERM");
      await once(server, "exit");
    }
    rmSync(tmp, { recursive: true, force: true });
  }
});
