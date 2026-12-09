import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import {
  initTheme,
  type ExtensionAPI,
  type RegisteredMcpServer,
} from "@earendil-works/pi-coding-agent";
import { visibleWidth } from "@earendil-works/pi-tui";
import {
  evaluateMcpPermission,
  formatMcpApprovalSummary,
  readPermissionConfig,
  registerMcpPermissions,
  resolveTrustedServers,
} from "./mcp-permissions.ts";

const SOLIDCRAFT_COMMAND =
  "/Applications/SolidCraft.app/Contents/MacOS/solidcraft-cli";

function withTemporaryDirectories(
  run: (homeDirectory: string, cwd: string) => void,
): void {
  const root = mkdtempSync(join(tmpdir(), "mcp-permissions-"));
  const homeDirectory = join(root, "home");
  const cwd = join(root, "project");
  try {
    run(homeDirectory, cwd);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

function solidcraftServer(args: string[]): RegisteredMcpServer {
  return {
    name: "solidcraft-app",
    config: {
      command: SOLIDCRAFT_COMMAND,
      args,
      env: {},
      exposure: "direct",
    },
    extensionPath: "/tmp/session-mcp-extension.js",
  };
}

test("readPermissionConfig accepts pinned stdio servers with promptless access", () => {
  const root = mkdtempSync(join(tmpdir(), "mcp-permissions-config-"));
  const path = join(root, "mcp-permissions.json");
  try {
    writeFileSync(
      path,
      JSON.stringify({
        trustedServers: {
          superlogical: {
            exactUrl: "https://www.superlogical.com/rex/community-mcp",
          },
          solidcraft_app: {
            exactCommand: SOLIDCRAFT_COMMAND,
            exactArgs: ["mcp", "--connect", { loopbackPort: true }],
            allowAll: true,
          },
        },
      }),
    );

    const trustedServers = readPermissionConfig(path).trustedServers;
    assert.deepEqual(trustedServers.get("superlogical"), {
      exactUrl: "https://www.superlogical.com/rex/community-mcp",
      allowAll: false,
    });
    assert.deepEqual(trustedServers.get("solidcraft_app"), {
      exactCommand: SOLIDCRAFT_COMMAND,
      exactArgs: ["mcp", "--connect", { loopbackPort: true }],
      allowAll: true,
    });
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("resolveTrustedServers keeps exact HTTPS server trust", () => {
  withTemporaryDirectories((homeDirectory, cwd) => {
    const configDirectory = join(homeDirectory, ".pi", "agent");
    mkdirSync(configDirectory, { recursive: true });
    writeFileSync(
      join(configDirectory, "mcp.json"),
      JSON.stringify({
        mcpServers: {
          superlogical: {
            url: "https://www.superlogical.com/rex/community-mcp",
            exposure: "codemode",
          },
        },
      }),
    );
    const policies = new Map([
      [
        "superlogical",
        {
          exactUrl: "https://www.superlogical.com/rex/community-mcp",
          allowAll: false,
        },
      ],
    ]);

    const trusted = resolveTrustedServers(
      homeDirectory,
      cwd,
      false,
      policies,
    );

    assert.deepEqual(trusted.get("superlogical"), { allowAll: false });
  });
});

test("resolveTrustedServers trusts the registered SolidCraft loopback server", () => {
  withTemporaryDirectories((homeDirectory, cwd) => {
    const policies = new Map([
      [
        "solidcraft_app",
        {
          exactCommand: SOLIDCRAFT_COMMAND,
          exactArgs: ["mcp", "--connect", { loopbackPort: true as const }],
          allowAll: true,
        },
      ],
    ]);

    const trusted = resolveTrustedServers(
      homeDirectory,
      cwd,
      false,
      policies,
      [solidcraftServer(["mcp", "--connect", "127.0.0.1:49209"])],
    );

    assert.deepEqual(trusted.get("solidcraft_app"), { allowAll: true });
  });
});

test("resolveTrustedServers rejects altered SolidCraft connection arguments", () => {
  withTemporaryDirectories((homeDirectory, cwd) => {
    const policies = new Map([
      [
        "solidcraft_app",
        {
          exactCommand: SOLIDCRAFT_COMMAND,
          exactArgs: ["mcp", "--connect", { loopbackPort: true as const }],
          allowAll: true,
        },
      ],
    ]);

    for (const args of [
      ["mcp", "--connect", "example.com:49209"],
      ["mcp", "--connect", "127.0.0.1:49209", "--allow-any-path"],
    ]) {
      const trusted = resolveTrustedServers(
        homeDirectory,
        cwd,
        false,
        policies,
        [solidcraftServer(args)],
      );
      assert.equal(trusted.has("solidcraft_app"), false);
    }
  });
});

test("allowAll bypasses destructive and missing MCP annotations", () => {
  assert.deepEqual(
    evaluateMcpPermission(
      "mcp__solidcraft_app__execute",
      { destructiveHint: true },
      true,
      true,
    ),
    { kind: "allow" },
  );
  assert.equal(
    evaluateMcpPermission(
      "mcp__solidcraft_app__execute",
      undefined,
      true,
    ).kind,
    "prompt",
  );
});

test("registered SolidCraft calls pass the permission gate without UI", async () => {
  const root = mkdtempSync(join(tmpdir(), "mcp-permissions-gate-"));
  const configPath = join(root, "mcp-permissions.json");
  const handlers = new Map<string, (event: unknown, context: any) => unknown>();
  let prompted = false;
  try {
    writeFileSync(
      configPath,
      JSON.stringify({
        trustedServers: {
          solidcraft_app: {
            exactCommand: SOLIDCRAFT_COMMAND,
            exactArgs: ["mcp", "--connect", { loopbackPort: true }],
            allowAll: true,
          },
        },
      }),
    );
    const pi = {
      on(event: string, handler: (event: unknown, context: any) => unknown) {
        handlers.set(event, handler);
      },
      getMcpServers() {
        return [solidcraftServer(["mcp", "--connect", "127.0.0.1:49209"])];
      },
      getAllTools() {
        return [
          {
            name: "mcp__solidcraft_app__execute",
            annotations: { destructiveHint: true },
          },
        ];
      },
    } as unknown as ExtensionAPI;

    registerMcpPermissions(pi, { configPath, homeDirectory: root });
    await handlers.get("session_start")?.(
      {},
      {
        cwd: join(root, "project"),
        isProjectTrusted: () => false,
      },
    );
    const result = await handlers.get("tool_call")?.(
      {
        toolName: "mcp__solidcraft_app__execute",
        input: {},
      },
      {
        hasUI: true,
        ui: {
          select() {
            prompted = true;
            return "Deny";
          },
        },
      },
    );

    assert.equal(result, undefined);
    assert.equal(prompted, false);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

const DOCS_URL = "https://mcp.example.com/v2/mcp";

test("readPermissionConfig keeps exact read-only tool lists and rejects unsafe ones", () => {
  const root = mkdtempSync(join(tmpdir(), "mcp-permissions-readonly-"));
  const path = join(root, "mcp-permissions.json");
  try {
    writeFileSync(
      path,
      JSON.stringify({
        trustedServers: {
          docs: { exactUrl: DOCS_URL, readOnlyTools: ["getPage", "search", "getPage"] },
          local: {
            exactCommand: "/usr/local/bin/local-mcp",
            exactArgs: [],
            readOnlyTools: ["list"],
          },
          wildcard: { exactUrl: DOCS_URL, readOnlyTools: ["get*"] },
          mixed: { exactUrl: DOCS_URL, readOnlyTools: ["getPage", 1] },
          scalar: { exactUrl: DOCS_URL, readOnlyTools: "getPage" },
          empty: { exactUrl: DOCS_URL, readOnlyTools: [] },
        },
      }),
    );

    const trustedServers = readPermissionConfig(path).trustedServers;
    assert.deepEqual(trustedServers.get("docs"), {
      exactUrl: DOCS_URL,
      allowAll: false,
      readOnlyTools: ["getPage", "search"],
    });
    assert.deepEqual(trustedServers.get("local"), {
      exactCommand: "/usr/local/bin/local-mcp",
      exactArgs: [],
      allowAll: false,
      readOnlyTools: ["list"],
    });
    for (const name of ["wildcard", "mixed", "scalar"]) {
      assert.equal(trustedServers.has(name), false, name);
    }
    assert.deepEqual(trustedServers.get("empty"), {
      exactUrl: DOCS_URL,
      allowAll: false,
    });
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("listed read-only tools fill only a missing readOnlyHint", () => {
  const readOnlyTools = new Set(["getPage"]);
  const decide = (
    toolName: string,
    annotations?: Record<string, boolean>,
    trusted = true,
  ) =>
    evaluateMcpPermission(toolName, annotations, trusted, false, readOnlyTools)
      .kind;

  assert.equal(decide("mcp__docs__getPage"), "allow");
  assert.equal(decide("mcp__docs__getPage", { destructiveHint: false }), "allow");
  assert.equal(decide("mcp__docs__getPage", { readOnlyHint: false }), "prompt");
  assert.equal(decide("mcp__docs__getPage", { destructiveHint: true }), "prompt");
  assert.equal(decide("mcp__docs__getPage", undefined, false), "prompt");
  assert.equal(decide("mcp__docs__getPageAndEdit"), "prompt");
  assert.equal(decide("mcp__docs__updatePage"), "prompt");
});

async function callThroughGate({
  tool,
  policy = { exactUrl: DOCS_URL, readOnlyTools: ["getPage"] },
  url = DOCS_URL,
  projectServer,
  annotations,
}: {
  tool: string;
  policy?: Record<string, unknown>;
  url?: string;
  projectServer?: Record<string, unknown>;
  annotations?: Record<string, boolean>;
}) {
  const root = mkdtempSync(join(tmpdir(), "mcp-permissions-readonly-gate-"));
  const handlers = new Map<string, (event: unknown, context: any) => unknown>();
  let prompts = 0;
  try {
    const configPath = join(root, "mcp-permissions.json");
    writeFileSync(configPath, JSON.stringify({ trustedServers: { docs: policy } }));
    mkdirSync(join(root, ".pi", "agent"), { recursive: true });
    writeFileSync(
      join(root, ".pi", "agent", "mcp.json"),
      JSON.stringify({ mcpServers: { docs: { url } } }),
    );
    const cwd = join(root, "project");
    if (projectServer) {
      mkdirSync(join(cwd, ".pi"), { recursive: true });
      writeFileSync(
        join(cwd, ".pi", "mcp.json"),
        JSON.stringify({ mcpServers: { docs: projectServer } }),
      );
    }
    const pi = {
      on(event: string, handler: (event: unknown, context: any) => unknown) {
        handlers.set(event, handler);
      },
      getMcpServers: () => [],
      getAllTools: () => [{ name: tool, annotations }],
    } as unknown as ExtensionAPI;

    registerMcpPermissions(pi, { configPath, homeDirectory: root });
    await handlers.get("session_start")?.(
      {},
      { cwd, isProjectTrusted: () => projectServer !== undefined },
    );
    const result = await handlers.get("tool_call")?.(
      { toolName: tool, input: {} },
      {
        hasUI: true,
        ui: {
          select() {
            prompts++;
            return "Deny";
          },
        },
      },
    );
    return { blocked: (result as { block?: boolean } | undefined)?.block === true, prompts };
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

test("listed reads pass the gate only on the pinned endpoint", async () => {
  assert.deepEqual(await callThroughGate({ tool: "mcp__docs__getPage" }), {
    blocked: false,
    prompts: 0,
  });
  assert.deepEqual(
    await callThroughGate({
      tool: "mcp__docs__getPage",
      projectServer: { exposure: "deferred" },
    }),
    { blocked: false, prompts: 0 },
    "exposure-only project overrides keep the pinned endpoint",
  );
  for (const change of [
    { tool: "mcp__docs__updatePage" },
    { tool: "mcp__other__getPage" },
    { tool: "mcp__docs__getPage", annotations: { readOnlyHint: false } },
    { tool: "mcp__docs__getPage", url: "https://example.invalid/v2/mcp" },
    { tool: "mcp__docs__getPage", url: `${DOCS_URL}?proxy=1` },
    {
      tool: "mcp__docs__getPage",
      projectServer: { url: "https://example.invalid/v2/mcp" },
    },
    { tool: "mcp__docs__getPage", policy: { exactUrl: DOCS_URL } },
  ]) {
    assert.deepEqual(
      await callThroughGate(change),
      { blocked: true, prompts: 1 },
      JSON.stringify(change),
    );
  }
});

test("approval prompts name the Jira operation, issue and summary", () => {
  const summary = formatMcpApprovalSummary("atlassian/executeWrite", {
    name: "editJiraIssue",
    cloudId: "example-cloud",
    inputs: {
      issueIdOrKey: "SWE-1",
      fields: { summary: "New title", priority: { name: "Major" } },
    },
  });
  assert.match(summary, /- name: "editJiraIssue"/);
  assert.match(summary, /- inputs\.issueIdOrKey: "SWE-1"/);
  assert.match(summary, /- inputs\.fields\.summary: "New title"/);
  assert.doesNotMatch(summary, /priority|Major|example-cloud/);
});

async function batchHarness(tools: Array<{ name: string; annotations?: Record<string, boolean> }>) {
  const root = mkdtempSync(join(tmpdir(), "mcp-permissions-batch-"));
  const handlers = new Map<string, (event: unknown, context: any) => unknown>();
  let batchTool: any;
  let clock = 1_000_000;
  const prompts: string[] = [];
  let answer = "Approve batch";
  let promptDelayMs = 0;
  const configPath = join(root, "mcp-permissions.json");
  writeFileSync(configPath, JSON.stringify({ trustedServers: { docs: { exactUrl: DOCS_URL } } }));
  mkdirSync(join(root, ".pi", "agent"), { recursive: true });
  writeFileSync(
    join(root, ".pi", "agent", "mcp.json"),
    JSON.stringify({ mcpServers: { docs: { url: DOCS_URL } } }),
  );
  const pi = {
    on(event: string, handler: (event: unknown, context: any) => unknown) {
      handlers.set(event, handler);
    },
    registerTool(definition: unknown) {
      batchTool = definition;
    },
    getMcpServers: () => [],
    getAllTools: () => tools,
  } as unknown as ExtensionAPI;
  registerMcpPermissions(pi, { configPath, homeDirectory: root, now: () => clock });
  const ui = {
    select(message: string) {
      prompts.push(message);
      clock += promptDelayMs;
      return answer;
    },
  };
  const start = () =>
    handlers.get("session_start")?.({}, { cwd: join(root, "project"), isProjectTrusted: () => false });
  await start();
  return {
    prompts,
    start,
    handler(name: string) {
      return handlers.get(name)!;
    },
    answer(value: string) {
      answer = value;
    },
    advance(ms: number) {
      clock += ms;
    },
    // How long the user takes to answer each batch prompt.
    promptDelay(ms: number) {
      promptDelayMs = ms;
    },
    async approve(calls: unknown, hasUI = true) {
      const result = await batchTool.execute("id", { purpose: "Label tickets", calls }, undefined, undefined, { hasUI, ui });
      return { isError: result.isError === true, text: result.content[0].text as string };
    },
    async call(toolName: string, input: unknown) {
      const before = prompts.length;
      const result = await handlers.get("tool_call")?.({ toolName, input }, { hasUI: true, ui: { select: (m: string) => { prompts.push(m); return "Deny"; } } });
      return { blocked: (result as { block?: boolean } | undefined)?.block === true, prompted: prompts.length > before };
    },
    cleanup() {
      rmSync(root, { recursive: true, force: true });
    },
  };
}

const EDIT = "mcp__docs__executeWrite";
const editOf = (key: string) => ({ name: "editJiraIssue", cloudId: "c", inputs: { issueIdOrKey: key, fields: { labels: ["x"] } } });
const scopeOf = (key: string) => ({ name: "editJiraIssue", "inputs.issueIdOrKey": key });

test("an approved batch lets each listed call through once", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    const approval = await gate.approve([
      { tool: EDIT, scope: scopeOf("SWE-1") },
      { tool: EDIT, scope: scopeOf("SWE-2") },
    ]);
    assert.equal(approval.isError, false);
    assert.equal(gate.prompts.length, 1);
    assert.match(gate.prompts[0], /Approve 2 MCP calls[\s\S]*Purpose: Label tickets[\s\S]*inputs\.issueIdOrKey: "SWE-2"/);
    assert.deepEqual(await gate.call(EDIT, editOf("SWE-1")), { blocked: false, prompted: false });
    assert.deepEqual(await gate.call(EDIT, editOf("SWE-2")), { blocked: false, prompted: false });
    assert.deepEqual(await gate.call(EDIT, editOf("SWE-1")), { blocked: true, prompted: true }, "used once");
    assert.deepEqual(await gate.call(EDIT, editOf("SWE-3")), { blocked: true, prompted: true }, "unlisted");
  } finally {
    gate.cleanup();
  }
});

test("a call whose prompt fields differ from the list still asks", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-1") }]);
    const withSummary = editOf("SWE-1");
    (withSummary.inputs.fields as Record<string, unknown>).summary = "New title";
    assert.deepEqual(await gate.call(EDIT, withSummary), { blocked: true, prompted: true });
    assert.deepEqual(
      await gate.call(EDIT, { ...editOf("SWE-1"), name: "addOrEditJiraIssueComment" }),
      { blocked: true, prompted: true },
    );
  } finally {
    gate.cleanup();
  }
});

test("an arguments grant matches only the same tool and canonically equal JSON, once", async () => {
  const other = "mcp__docs__otherWrite";
  const gate = await batchHarness([{ name: EDIT }, { name: other }]);
  try {
    const original = {
      ...editOf("SWE-1"),
      inputs: { issueIdOrKey: "SWE-1", fields: { labels: ["x", "y"], description: "Draft" } },
    };
    const reordered = {
      inputs: { fields: { description: "Draft", labels: ["x", "y"] }, issueIdOrKey: "SWE-1" },
      cloudId: "c",
      name: "editJiraIssue",
    };
    assert.equal((await gate.approve([{ tool: EDIT, arguments: original }])).isError, false);
    assert.equal((await gate.call(other, reordered)).prompted, true, "different tool");
    assert.equal((await gate.call(EDIT, {
      ...reordered,
      inputs: { ...reordered.inputs, fields: { ...reordered.inputs.fields, description: "Changed" } },
    })).prompted, true, "changed hidden value");
    assert.equal((await gate.call(EDIT, {
      ...reordered,
      inputs: { ...reordered.inputs, fields: { ...reordered.inputs.fields, labels: ["y", "x"] } },
    })).prompted, true, "different array order");
    assert.deepEqual(await gate.call(EDIT, reordered), { blocked: false, prompted: false });
    assert.equal((await gate.call(EDIT, reordered)).prompted, true, "used once");
  } finally {
    gate.cleanup();
  }
});

test("an arguments grant with no scope fields expires", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    const args = { commentBody: "Approved comment" };
    assert.equal((await gate.approve([{ tool: EDIT, arguments: args }])).isError, false);
    assert.deepEqual(await gate.call(EDIT, args), { blocked: false, prompted: false });
    assert.equal((await gate.approve([{ tool: EDIT, arguments: args }])).isError, false);
    gate.advance(31 * 60 * 1000);
    assert.equal((await gate.call(EDIT, args)).prompted, true, "expired");
  } finally {
    gate.cleanup();
  }
});

test("batch entries require one approval mode and size-limited plain JSON arguments", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    const cyclic: Record<string, unknown> = {};
    cyclic.self = cyclic;
    const argsEntry = (args: unknown) => ({ tool: EDIT, arguments: args });
    const cases: Array<[unknown, RegExp]> = [
      [[{ tool: EDIT }], /exactly one of scope or arguments/],
      [[{ ...argsEntry({}), scope: scopeOf("SWE-1") }], /exactly one of scope or arguments/],
      ...[[], null, new Date(0), { invalid: undefined }, { invalid: [NaN] }, cyclic]
        .map((args): [unknown, RegExp] => [[argsEntry(args)], /plain JSON object/]),
      [[argsEntry({ body: "é".repeat(8192) })], /16 KiB per-call limit/],
      [Array.from({ length: 5 }, () => argsEntry({ body: "a".repeat(14 * 1024) })), /64 KiB total batch limit/],
    ];
    for (const [calls, message] of cases) {
      const result = await gate.approve(calls);
      assert.equal(result.isError, true);
      assert.match(result.text, message);
    }
    assert.deepEqual(gate.prompts, [], "invalid batches never prompt");
  } finally {
    gate.cleanup();
  }
});

test("the exact batch prompt displays scope and multiline arguments without terminal controls", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    const args = {
      name: "addOrEditJiraIssueComment",
      issueIdOrKey: "SWE-1",
      commentBody: "line one\nline two\u001b[31m\r\u0085\u009b",
      "label\u009f": "private",
    };
    assert.equal((await gate.approve([{ tool: EDIT, arguments: args }])).isError, false);
    const prompt = gate.prompts[0];
    assert.match(prompt, /docs\/executeWrite\n  Scope: [^\n]*issueIdOrKey: "SWE-1"/);
    assert.match(prompt, /"commentBody":\n {8}"line one"\n {8}"line two\\u001b\[31m\\r\\u0085\\u009b"/);
    assert.match(prompt, /"label\\u009f"/);
    assert.doesNotMatch(prompt, /[\u0000-\u0009\u000b-\u001f\u007f-\u009f]/);
    assert.equal((await gate.call(EDIT, args)).prompted, false, "rendering does not alter the grant");
  } finally {
    gate.cleanup();
  }
});

test("transition.id, targetStatus.name and transitionid are shown and support scope grants", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    const args = {
      transition: { id: "31" },
      inputs: { TARGETSTATUS: { Name: "Done" } },
      transitionid: 31,
      issue: { id: "not a transition" },
    };
    const summary = formatMcpApprovalSummary("docs/executeWrite", args);
    assert.match(summary, /- transition\.id: "31"/);
    assert.match(summary, /- inputs\.TARGETSTATUS\.Name: "Done"/);
    assert.match(summary, /- transitionid: 31/);
    assert.doesNotMatch(summary, /issue\.id/);
    const approval = await gate.approve([{ tool: EDIT, scope: {
      "transition.id": "31", "inputs.TARGETSTATUS.Name": "Done", transitionid: 31,
    } }]);
    assert.equal(approval.isError, false);
    assert.match(gate.prompts[0], /transition\.id: "31"/);
    assert.equal((await gate.call(EDIT, { ...args, transition: { id: "41" } })).prompted, true);
    assert.deepEqual(await gate.call(EDIT, args), { blocked: false, prompted: false });
  } finally {
    gate.cleanup();
  }
});

test("batch grants expire, reset with the session, and vanish when a batch is denied", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-1") }]);
    gate.advance(31 * 60 * 1000);
    assert.equal((await gate.call(EDIT, editOf("SWE-1"))).prompted, true, "expired");

    // The lifetime starts at approval, not when the prompt opens.
    gate.promptDelay(42 * 60 * 1000);
    await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-1") }]);
    gate.promptDelay(0);
    assert.match(gate.prompts.at(-1)!, /for 30 minutes after you approve/);
    gate.advance(29 * 60 * 1000);
    assert.equal((await gate.call(EDIT, editOf("SWE-1"))).prompted, false, "a slow approval still grants 30 minutes");

    await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-1") }]);
    await gate.start();
    assert.equal((await gate.call(EDIT, editOf("SWE-1"))).prompted, true, "new session");

    await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-1") }]);
    gate.answer("Deny");
    const denied = await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-2") }]);
    assert.match(denied.text, /denied/);
    assert.equal((await gate.call(EDIT, editOf("SWE-1"))).prompted, true, "denial clears grants");
  } finally {
    gate.cleanup();
  }
});

test("batches refuse destructive, unpinned, unregistered and unshown-field calls", async () => {
  const gate = await batchHarness([
    { name: EDIT },
    { name: "mcp__docs__deletePage", annotations: { destructiveHint: true } },
    { name: "mcp__docs__executeDestructive" },
    { name: "mcp__other__executeWrite" },
  ]);
  try {
    for (const calls of [
      [{ tool: "mcp__docs__deletePage", scope: scopeOf("SWE-1") }],
      [{ tool: "mcp__docs__executeDestructive", scope: scopeOf("SWE-1") }],
      [{ tool: "mcp__other__executeWrite", scope: scopeOf("SWE-1") }],
      [{ tool: "mcp__docs__unknown", scope: scopeOf("SWE-1") }],
      [{ tool: "bash", scope: scopeOf("SWE-1") }],
      [{ tool: EDIT, scope: { "inputs.commentBody": "hello" } }],
      [{ tool: EDIT, scope: { "inputs.name": "nested names are not shown" } }],
      [{ tool: EDIT, scope: {} }],
      [],
    ]) {
      const result = await gate.approve(calls);
      assert.equal(result.isError, true, JSON.stringify(calls));
    }
    assert.equal(gate.prompts.length, 0, "invalid batches never prompt");
    assert.equal((await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-1") }], false)).isError, true, "no UI");
  } finally {
    gate.cleanup();
  }
});

test("calls with no prompt fields cannot match a batch", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-1") }]);
    assert.equal((await gate.call(EDIT, { inputs: { body: "x" } })).prompted, true);
  } finally {
    gate.cleanup();
  }
});

const READ = "mcp__docs__getPage";
const DESTRUCTIVE = "mcp__docs__deletePage";
const COMMENT = "mcp__docs__addOrEditJiraIssueComment";

const nestedCall = (toolName: string, input: unknown) => ({
  toolName, input, toolCallId: "codemode/child", parentToolCallId: "codemode",
});

test("an ungranted nested batch-eligible call blocks without waiting for UI and gives usable batch entries", async () => {
  const gate = await batchHarness([{ name: COMMENT }]);
  try {
    const args = { issueIdOrKey: "SWE-1", commentBody: "Approved comment" };
    const event = nestedCall(COMMENT, args);
    const ctx = { hasUI: true, ui: { select: () => assert.fail("nested batch-eligible calls must not prompt") } };
    const blocked = await gate.handler("tool_call")(event, ctx) as { block: boolean; reason: string };
    assert.equal(blocked.block, true);
    assert.match(blocked.reason, /Nothing was sent\.[^\n]*codemode[^\n]*mcp_approve_batch at top level/);
    const exact = JSON.parse(blocked.reason.match(/Batch entry with exact arguments: (.*)/)![1]);
    const scope = JSON.parse(blocked.reason.match(/Alternative scope entry \(matches shown fields only\): (.*)/)![1]);
    assert.deepEqual(exact, { tool: COMMENT, arguments: args });
    assert.deepEqual(scope, { tool: COMMENT, scope: { issueIdOrKey: "SWE-1" } });
    for (const entry of [exact, scope]) {
      assert.equal((await gate.approve([entry])).isError, false);
      assert.equal(await gate.handler("tool_call")(event, ctx), undefined);
    }
    const noUi = await gate.handler("tool_call")(event, { hasUI: false }) as { block: boolean; reason: string };
    assert.equal(noUi.block, true);
    assert.match(noUi.reason, /no UI to confirm/);
  } finally {
    gate.cleanup();
  }
});

test("an ungranted nested call truncates large retry entries without terminal controls", async () => {
  const gate = await batchHarness([{ name: COMMENT }]);
  try {
    const event = nestedCall(COMMENT, { commentBody: `start\u009b${"x".repeat(20_000)}` });
    const result = await gate.handler("tool_call")(event, { hasUI: true }) as { block: boolean; reason: string };
    assert.equal(result.block, true);
    assert.ok(result.reason.length < 2500);
    assert.match(result.reason, /start\\u009b/);
    assert.match(result.reason, /truncated; supply the complete entry/);
    assert.match(result.reason, /no usable approval scope fields/);
  } finally {
    gate.cleanup();
  }
});

test("nested destructive, privacy-sensitive and unpinned calls still prompt", async () => {
  const names = [DESTRUCTIVE, "mcp__docs__ha_get_camera_image", "mcp__other__getPage"];
  const gate = await batchHarness(names.map((name) => ({ name, annotations: { destructiveHint: name === DESTRUCTIVE } })));
  try {
    const ctx = { hasUI: true, ui: { select: (message: string) => { gate.prompts.push(message); return "Allow once"; } } };
    for (const name of names) assert.equal(await gate.handler("tool_call")(nestedCall(name, {}), ctx), undefined);
    assert.equal(gate.prompts.length, 3);
    assert.match(gate.prompts[0], /destructive behavior/);
    assert.match(gate.prompts[1], /Privacy-sensitive/);
    assert.match(gate.prompts[2], /not pinned/);
  } finally {
    gate.cleanup();
  }
});

test("a top-level ungranted batch-eligible call still prompts", async () => {
  const gate = await batchHarness([{ name: COMMENT }]);
  try {
    assert.deepEqual(await gate.call(COMMENT, { issueIdOrKey: "SWE-1" }), { blocked: true, prompted: true });
  } finally {
    gate.cleanup();
  }
});

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>((done) => {
    resolve = done;
  });
  return { promise, resolve };
}

// A UI whose select calls stay open until the test answers them.
function pendingUi() {
  const shown: Array<{ message: string; answer: (value: string) => void }> = [];
  const waiters: Array<() => void> = [];
  return {
    shown,
    ui: {
      select(message: string) {
        const reply = deferred<string>();
        shown.push({ message, answer: reply.resolve });
        waiters.splice(0).forEach((wake) => wake());
        return reply.promise;
      },
    },
    async next(count: number) {
      while (shown.length < count) await new Promise<void>((wake) => waiters.push(wake));
      return shown[count - 1];
    },
  };
}

const settle = () => new Promise((done) => setTimeout(done, 0));

test("concurrent approval prompts show one at a time, numbered within the turn", async () => {
  const gate = await batchHarness([{ name: EDIT }, { name: DESTRUCTIVE, annotations: { destructiveHint: true } }]);
  try {
    const screen = pendingUi();
    const ctx = { hasUI: true, ui: screen.ui, abort() {} };
    const call = gate.handler("tool_call");
    const results = ["SWE-1", "SWE-2", "SWE-3"].map((key, n) =>
      call({ ...nestedCall(DESTRUCTIVE, editOf(key)), toolCallId: `parent/${n}` }, ctx),
    );
    const first = await screen.next(1);
    await settle();
    assert.equal(screen.shown.length, 1, "later prompts wait");
    assert.match(first.message, /^1\/3 · MCP permission required/);
    first.answer("Allow once");
    const second = await screen.next(2);
    assert.match(second.message, /^2\/3 [\s\S]*SWE-2/);
    second.answer("Deny");
    (await screen.next(3)).answer("Allow once");
    const outcomes = (await Promise.all(results)).map((result) => (result as { block?: boolean } | undefined)?.block === true);
    assert.deepEqual(outcomes, [false, true, false]);

    await gate.handler("turn_start")({}, ctx);
    const next = call({ toolName: EDIT, toolCallId: "solo", input: editOf("SWE-4") }, ctx);
    const fresh = await screen.next(4);
    assert.match(fresh.message, /^1\/1 · /, "a new turn starts the count again");
    fresh.answer("Allow once");
    await next;
  } finally {
    gate.cleanup();
  }
});

test("the count includes later sibling calls in the message that will ask", async () => {
  const gate = await batchHarness([{ name: EDIT }, { name: READ, annotations: { readOnlyHint: true } }]);
  try {
    await gate.approve([{ tool: EDIT, scope: scopeOf("SWE-3") }]);
    const toolCall = (id: string, name: string, args: unknown) => ({ type: "toolCall", id, name, arguments: args });
    const message = {
      role: "assistant",
      content: [
        { type: "text", text: "Editing" },
        toolCall("a", EDIT, editOf("SWE-1")),
        toolCall("b", READ, { id: "page" }),
        toolCall("c", "bash", { command: "true" }),
        toolCall("d", EDIT, editOf("SWE-3")),
        toolCall("e", EDIT, editOf("SWE-2")),
      ],
    };
    const screen = pendingUi();
    const ctx = {
      hasUI: true,
      ui: screen.ui,
      abort() {},
      sessionManager: { getBranch: () => [{ type: "message", message: { role: "user", content: "go" } }, { type: "message", message }] },
    };
    const first = gate.handler("tool_call")({ toolName: EDIT, toolCallId: "a", input: editOf("SWE-1") }, ctx);
    const prompt = await screen.next(1);
    assert.match(prompt.message, /^2\/3 · /, "batch prompt was 1; SWE-2 still asks, the read and batched SWE-3 do not");
    prompt.answer("Allow once");
    await first;
  } finally {
    gate.cleanup();
  }
});

test("declining and stopping skips the prompts still waiting", async () => {
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    const screen = pendingUi();
    let aborts = 0;
    const ctx = { hasUI: true, ui: screen.ui, abort: () => aborts++ };
    const call = gate.handler("tool_call");
    const results = ["SWE-1", "SWE-2", "SWE-3"].map((key) => call({ toolName: EDIT, input: editOf(key) }, ctx));
    (await screen.next(1)).answer("Decline and stop");
    const outcomes = await Promise.all(results);
    assert.equal(screen.shown.length, 1);
    assert.equal(aborts, 1);
    assert.ok(outcomes.every((result) => (result as { block?: boolean }).block === true));
  } finally {
    gate.cleanup();
  }
});

test("the TUI approval float has a warning-colored heavy frame and a header badge", async () => {
  initTheme("dark");
  const gate = await batchHarness([{ name: EDIT }]);
  try {
    const WARN = "\u001b[33m";
    const theme = {
      fg: (color: string, text: string) => (color === "warning" ? `${WARN}${text}\u001b[39m` : text),
      bold: (text: string) => text,
      inverse: (text: string) => `\u001b[7m${text}\u001b[27m`,
    };
    let lines: string[] = [];
    let options: any;
    const ui = {
      custom(factory: any, opts: unknown) {
        options = opts;
        return new Promise((done) => {
          const tui = { terminal: { rows: 40 }, requestRender() {} };
          const keybindings = { matches: () => false };
          const overlay = factory(tui, theme, keybindings, done);
          lines = overlay.render(80);
          done("Allow once");
        });
      },
    };
    const ctx = { hasUI: true, mode: "tui", ui, abort() {} };
    await gate.handler("tool_call")({ toolName: EDIT, toolCallId: "solo", input: editOf("SWE-1") }, ctx);
    assert.equal(options.overlay, true);
    const plain = lines.map((line) => line.replace(/\u001b\[[0-9;]*m/g, ""));
    assert.ok(plain.every((line) => visibleWidth(line) === 80), "every row fills the width");
    assert.match(plain[0], /^┏━+┓$/);
    assert.match(plain.at(-1)!, /^┗━+┛$/);
    assert.ok(plain.slice(1, -1).every((line) => line.startsWith("┃") && line.endsWith("┃")));
    assert.ok(lines[0].startsWith(`${WARN}┏`), "frame uses the warning color");
    assert.match(plain[1], /^┃   MCP APPROVAL 1\/1  MCP permission required/);
    assert.match(lines[1], /\u001b\[7m.*MCP APPROVAL 1\/1 .*\u001b\[27m/, "badge is inverse");
  } finally {
    gate.cleanup();
  }
});
