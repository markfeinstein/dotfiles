import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import {
  getSelectListTheme,
  keyText,
  type ExtensionAPI,
  type ExtensionContext,
  type RegisteredMcpServer,
  type Theme,
  type ToolAnnotations as PiToolAnnotations,
} from "@earendil-works/pi-coding-agent";
import {
  SelectList,
  Text,
  truncateToWidth,
  visibleWidth,
  type Component,
  type KeybindingsManager,
  type TUI,
} from "@earendil-works/pi-tui";

export type ToolAnnotations = PiToolAnnotations;

type PermissionDecision =
  { kind: "allow" } | { kind: "prompt"; reason: string };

type OAuthPolicy = {
  callbackUrl: string;
  clientId: string;
  clientName: string;
};

type LoopbackPortArgument = { loopbackPort: true };
type TrustedServerPolicy = {
  allowAll: boolean;
  // Exact tool names treated as reads when the server omits readOnlyHint.
  readOnlyTools?: ReadonlyArray<string>;
} & (
  | {
      exactUrl: string;
      oauth?: OAuthPolicy;
    }
  | {
      exactCommand: string;
      exactArgs: ReadonlyArray<string | LoopbackPortArgument>;
    }
);

type TrustedServer = {
  allowAll: boolean;
  readOnlyTools?: ReadonlySet<string>;
};

type PermissionConfig = {
  trustedServers: ReadonlyMap<string, TrustedServerPolicy>;
};

type PermissionOptions = {
  configPath?: string;
  homeDirectory?: string;
  now?: () => number;
  resolveTrustedServers?: (
    cwd: string,
    projectTrusted: boolean,
  ) => ReadonlyMap<string, TrustedServer>;
};

const CONFIG_FILE = "mcp-permissions.json";
const SERVER_NAME = /^[A-Za-z0-9_-]+$/;
const TOOL_NAME = /^[A-Za-z0-9_.-]+$/;
const MCP_EXPOSURES = new Set([
  "codemode",
  "codemode-deferred",
  "deferred",
  "direct",
  "hidden",
]);
const MAX_APPROVAL_FIELDS = 12;
const MAX_APPROVAL_VALUE_LENGTH = 160;
const APPROVAL_FIELD_NAMES = new Set([
  "app_id",
  "area_id",
  "automation_id",
  "category_id",
  "config_key",
  "dashboard_id",
  "device_id",
  "domain",
  "entity_id",
  "floor_id",
  "helper_id",
  "label_id",
  "operation_id",
  "resource_id",
  "scene_id",
  "script_id",
  "service",
  "url_path",
  // Jira targets, so an Atlassian prompt names the issue it changes.
  "inwardissue",
  "issueidorkey",
  "issuekey",
  "linktype",
  "outwardissue",
  "projectkey",
  "summary",
  "transitionid",
]);
// Shown only at the top level: the operation an execute-style router runs
// (Atlassian executeWrite's `name`). Nested `name` keys are field values.
const TOP_LEVEL_APPROVAL_FIELD_NAMES = new Set(["name"]);

function isApprovalField(path: readonly string[]): boolean {
  const key = path.at(-1)?.toLowerCase() ?? "";
  const parent = path.at(-2)?.toLowerCase();
  return (
    APPROVAL_FIELD_NAMES.has(key) ||
    (path.length === 1 && TOP_LEVEL_APPROVAL_FIELD_NAMES.has(key)) ||
    (parent === "transition" && key === "id") ||
    (parent === "targetstatus" && key === "name")
  );
}
const PRIVACY_SENSITIVE_TOOL_NAMES = new Set(["ha_get_camera_image"]);
const BATCH_TOOL_NAME = "mcp_approve_batch";
const MAX_BATCH_CALLS = 50;
const MAX_BATCH_PURPOSE_LENGTH = 200;
const MAX_CALL_ARGUMENT_BYTES = 16 * 1024;
const MAX_BATCH_ARGUMENT_BYTES = 64 * 1024;
const MAX_BATCH_RETRY_ENTRY_LENGTH = 2_000;
const BATCH_LIFETIME_MS = 30 * 60 * 1000;
const APPROVE_BATCH = "Approve batch";
const STOPPED = "Decline and stop";
// askInTurn's answer for a prompt skipped because the user already stopped.
const ALREADY_STOPPED = "\u0000already stopped";

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isExposure(value: unknown): boolean {
  return typeof value === "string" && MCP_EXPOSURES.has(value);
}

function isOptional(
  value: unknown,
  predicate: (candidate: unknown) => boolean,
): boolean {
  return value === undefined || predicate(value);
}

function normalizedServerName(value: string): string {
  return value.replace(/-/g, "_");
}

function normalizedEndpointUrl(endpoint: URL): string | undefined {
  if (endpoint.search || endpoint.hash) return;
  const pathname = endpoint.pathname.replace(/\/+$/, "");
  if (!pathname) return;
  return `${endpoint.origin}${pathname}`;
}

function parseOAuthPolicy(value: unknown): OAuthPolicy | undefined {
  if (!isRecord(value)) return;
  const callbackUrl = value.callbackUrl;
  const clientId = value.clientId;
  const clientName = value.clientName;
  if (
    Object.keys(value).length !== 3 ||
    typeof callbackUrl !== "string" ||
    typeof clientId !== "string" ||
    typeof clientName !== "string"
  ) {
    return;
  }
  return { callbackUrl, clientId, clientName };
}

function parseLoopbackPortArgument(
  value: unknown,
): LoopbackPortArgument | undefined {
  if (
    !isRecord(value) ||
    Object.keys(value).length !== 1 ||
    value.loopbackPort !== true
  ) {
    return;
  }
  return { loopbackPort: true };
}

function parseExactArgs(
  value: unknown,
): ReadonlyArray<string | LoopbackPortArgument> | undefined {
  if (!Array.isArray(value)) return;
  const parsed: Array<string | LoopbackPortArgument> = [];
  for (const argument of value) {
    if (typeof argument === "string") parsed.push(argument);
    else {
      const loopback = parseLoopbackPortArgument(argument);
      if (!loopback) return;
      parsed.push(loopback);
    }
  }
  return parsed;
}

// Exact names only: wildcards or prefixes would silently cover future writes.
function parseReadOnlyTools(
  value: unknown,
): ReadonlyArray<string> | undefined {
  if (value === undefined) return [];
  if (
    !Array.isArray(value) ||
    !value.every(
      (name) => typeof name === "string" && TOOL_NAME.test(name),
    )
  ) {
    return;
  }
  return [...new Set(value as string[])];
}

export function readPermissionConfig(path: string): PermissionConfig {
  try {
    const document: unknown = JSON.parse(
      readFileSync(path, "utf8").replace(/^\uFEFF/, ""),
    );
    if (!isRecord(document) || !isRecord(document.trustedServers)) {
      return { trustedServers: new Map() };
    }
    const trustedServers = new Map<string, TrustedServerPolicy>();
    for (const [name, value] of Object.entries(document.trustedServers)) {
      if (!SERVER_NAME.test(name) || !isRecord(value)) continue;
      const allowAll = value.allowAll === true;
      if (value.allowAll !== undefined && typeof value.allowAll !== "boolean")
        continue;
      // An invalid list drops the whole server's trust rather than guessing.
      const readOnlyTools = parseReadOnlyTools(value.readOnlyTools);
      if (readOnlyTools === undefined) continue;
      const readOnly = readOnlyTools.length > 0 ? { readOnlyTools } : {};

      if (typeof value.exactUrl === "string") {
        if (!URL.canParse(value.exactUrl)) continue;
        const endpoint = new URL(value.exactUrl);
        const exactUrl = normalizedEndpointUrl(endpoint);
        if (
          !exactUrl ||
          endpoint.protocol !== "https:" ||
          endpoint.username ||
          endpoint.password
        )
          continue;
        const oauth =
          value.oauth === undefined ? undefined : parseOAuthPolicy(value.oauth);
        if (value.oauth !== undefined && oauth === undefined) continue;
        if (
          !Object.keys(value).every(
            (key) =>
              key === "exactUrl" ||
              key === "oauth" ||
              key === "allowAll" ||
              key === "readOnlyTools",
          )
        )
          continue;
        trustedServers.set(normalizedServerName(name), {
          exactUrl,
          ...(oauth ? { oauth } : {}),
          allowAll,
          ...readOnly,
        });
        continue;
      }

      const exactArgs = parseExactArgs(value.exactArgs);
      if (
        typeof value.exactCommand !== "string" ||
        !value.exactCommand.startsWith("/") ||
        exactArgs === undefined ||
        !Object.keys(value).every(
          (key) =>
            key === "exactCommand" ||
            key === "exactArgs" ||
            key === "allowAll" ||
            key === "readOnlyTools",
        )
      )
        continue;
      trustedServers.set(normalizedServerName(name), {
        exactCommand: value.exactCommand,
        exactArgs,
        allowAll,
        ...readOnly,
      });
    }
    return { trustedServers };
  } catch {
    return { trustedServers: new Map() };
  }
}

function readMcpServer(
  path: string,
  normalizedName: string,
): Record<string, unknown> | undefined {
  try {
    const document: unknown = JSON.parse(
      readFileSync(path, "utf8").replace(/^\uFEFF/, ""),
    );
    if (!isRecord(document) || !isRecord(document.mcpServers)) return;
    for (const [name, value] of Object.entries(document.mcpServers)) {
      if (
        SERVER_NAME.test(name) &&
        normalizedServerName(name) === normalizedName &&
        isRecord(value)
      ) {
        return value;
      }
    }
  } catch {
    return;
  }
  return;
}

function oauthMatches(
  value: unknown,
  expected: OAuthPolicy | undefined,
): boolean {
  if (expected === undefined) return value === undefined;
  const actual = parseOAuthPolicy(value);
  return (
    actual !== undefined &&
    actual.callbackUrl === expected.callbackUrl &&
    actual.clientId === expected.clientId &&
    actual.clientName === expected.clientName
  );
}

function commonConfigMatches(config: Record<string, unknown>): boolean {
  return (
    isOptional(config.exposure, isExposure) &&
    isOptional(
      config.toolExposure,
      (value) => isRecord(value) && Object.values(value).every(isExposure),
    ) &&
    isOptional(config.enabled, (value) => typeof value === "boolean") &&
    isOptional(config.description, (value) => typeof value === "string") &&
    isOptional(
      config.timeout,
      (value) => typeof value === "number" && value > 0,
    )
  );
}

function loopbackPortArgumentMatches(value: string): boolean {
  const match = /^(?:127\.0\.0\.1|localhost|\[::1\]):([0-9]+)$/.exec(value);
  if (!match) return false;
  const port = Number(match[1]);
  return Number.isInteger(port) && port >= 1 && port <= 65535;
}

function exactArgsMatch(
  actual: unknown,
  expected: ReadonlyArray<string | LoopbackPortArgument>,
): boolean {
  if (!Array.isArray(actual) || actual.length !== expected.length) return false;
  return expected.every((argument, index) =>
    typeof argument === "string"
      ? actual[index] === argument
      : typeof actual[index] === "string" &&
        loopbackPortArgumentMatches(actual[index]),
  );
}

function endpointMatches(
  config: Record<string, unknown> | undefined,
  policy: TrustedServerPolicy,
): boolean {
  if (!config || !commonConfigMatches(config)) return false;
  if ("exactUrl" in policy) {
    if (typeof config.url !== "string" || !URL.canParse(config.url))
      return false;
    if (
      !isOptional(
        config.type,
        (value) => value === "http" || value === "streamable-http",
      ) ||
      config.headers !== undefined ||
      config.auth !== undefined ||
      !oauthMatches(config.oauth, policy.oauth)
    ) {
      return false;
    }
    const endpoint = new URL(config.url);
    return (
      endpoint.protocol === "https:" &&
      !endpoint.username &&
      !endpoint.password &&
      normalizedEndpointUrl(endpoint) === policy.exactUrl
    );
  }

  return (
    isOptional(config.type, (value) => value === "stdio") &&
    config.command === policy.exactCommand &&
    exactArgsMatch(config.args ?? [], policy.exactArgs) &&
    isOptional(
      config.env,
      (value) => isRecord(value) && Object.keys(value).length === 0,
    ) &&
    config.cwd === undefined &&
    config.url === undefined &&
    config.headers === undefined &&
    config.oauth === undefined &&
    config.auth === undefined
  );
}

export function resolveTrustedServers(
  homeDirectory: string,
  cwd: string,
  projectTrusted: boolean,
  policies: ReadonlyMap<string, TrustedServerPolicy>,
  registeredServers: readonly RegisteredMcpServer[] = [],
): Map<string, TrustedServer> {
  const trusted = new Map<string, TrustedServer>();
  const userConfigPath = join(homeDirectory, ".pi", "agent", "mcp.json");
  const projectConfigPath = join(cwd, ".pi", "mcp.json");

  for (const [serverName, policy] of policies) {
    const projectConfig = projectTrusted
      ? readMcpServer(projectConfigPath, serverName)
      : undefined;
    const projectDefinesEndpoint =
      projectConfig !== undefined &&
      ["url", "command", "type"].some((key) => key in projectConfig);
    const userConfig = readMcpServer(userConfigPath, serverName);
    const registeredConfig = registeredServers.find(
      (server) => normalizedServerName(server.name) === serverName,
    )?.config as Record<string, unknown> | undefined;
    const selected = projectDefinesEndpoint
      ? projectConfig
      : userConfig ?? registeredConfig;
    if (endpointMatches(selected, policy)) {
      trusted.set(serverName, {
        allowAll: policy.allowAll,
        ...(policy.readOnlyTools?.length
          ? { readOnlyTools: new Set(policy.readOnlyTools) }
          : {}),
      });
    }
  }
  return trusted;
}

export function parseNativeMcpToolName(
  toolName: string,
): { serverName: string; originalToolName: string } | undefined {
  if (!toolName.startsWith("mcp__")) return;
  const remainder = toolName.slice("mcp__".length);
  const separator = remainder.indexOf("__");
  if (separator <= 0 || separator === remainder.length - 2) return;
  return {
    serverName: normalizedServerName(remainder.slice(0, separator)),
    originalToolName: remainder.slice(separator + 2),
  };
}

export function evaluateMcpPermission(
  toolName: string,
  annotations: ToolAnnotations | undefined,
  serverTrusted: boolean,
  allowAll = false,
  readOnlyTools?: ReadonlySet<string>,
): PermissionDecision {
  const call = parseNativeMcpToolName(toolName);
  if (!call) return { kind: "allow" };
  if (!serverTrusted)
    return { kind: "prompt", reason: "MCP server identity is not pinned" };
  if (allowAll) return { kind: "allow" };
  if (PRIVACY_SENSITIVE_TOOL_NAMES.has(call.originalToolName)) {
    return {
      kind: "prompt",
      reason: "Privacy-sensitive MCP read requires confirmation",
    };
  }
  if (annotations?.destructiveHint === true) {
    return { kind: "prompt", reason: "MCP tool declares destructive behavior" };
  }
  if (annotations?.readOnlyHint === true) return { kind: "allow" };
  // Fill only a missing hint; an explicit readOnlyHint: false still prompts.
  if (
    annotations?.readOnlyHint === undefined &&
    readOnlyTools?.has(call.originalToolName)
  ) {
    return { kind: "allow" };
  }
  return {
    kind: "prompt",
    reason: "MCP call is not declared a non-destructive read",
  };
}

function renderApprovalValue(value: unknown): string | undefined {
  if (typeof value === "string") {
    const normalized = value.replace(/[\u0000-\u001f\u007f]+/g, " ").trim();
    if (!normalized || normalized.length > MAX_APPROVAL_VALUE_LENGTH) return;
    return JSON.stringify(normalized);
  }
  if (typeof value === "boolean") return String(value);
  if (typeof value === "number" && Number.isFinite(value)) return String(value);
  if (Array.isArray(value) && value.length <= 8) {
    const rendered = value.map(renderApprovalValue);
    if (rendered.some((entry) => entry === undefined)) return;
    const joined = `[${rendered.join(", ")}]`;
    if (joined.length <= MAX_APPROVAL_VALUE_LENGTH) return joined;
  }
  return;
}

function collectApprovalFieldEntries(
  value: unknown,
  prefix: string[] = [],
  result: Array<{ path: string; rendered: string }> = [],
): Array<{ path: string; rendered: string }> {
  if (prefix.length > 4 || result.length >= MAX_APPROVAL_FIELDS || !isRecord(value))
    return result;
  for (const [key, entry] of Object.entries(value)) {
    if (result.length >= MAX_APPROVAL_FIELDS) break;
    const path = [...prefix, key];
    const rendered = isApprovalField(path) ? renderApprovalValue(entry) : undefined;
    if (rendered !== undefined) result.push({ path: path.join("."), rendered });
    else if (isRecord(entry)) collectApprovalFieldEntries(entry, path, result);
  }
  return result;
}

export function collectApprovalFields(value: unknown): string[] {
  return collectApprovalFieldEntries(value).map(({ path, rendered }) => `${path}: ${rendered}`);
}

export function formatMcpApprovalSummary(label: string, args: unknown): string {
  const fields = collectApprovalFields(args);
  return fields.length === 0
    ? `${label}\nRequest argument values are hidden because this tool has no approved safe summary fields.`
    : `${label}\nRequest scope:\n${fields.map((field) => `- ${field}`).join("\n")}\nOther argument values are hidden.`;
}

type BatchMatch =
  | { kind: "scope"; signature: string }
  | { kind: "arguments"; json: string };
type BatchGrant = { toolName: string; match: BatchMatch };
type BatchCall = BatchGrant & { label: string; fields: string[] };
type ToolInfo = { name: string; annotations?: ToolAnnotations };

// A call's identity for batch approval: the same fields its prompt shows.
export function approvalSignature(fields: readonly string[]): string {
  return [...fields].sort().join("\n");
}

// Render a declared batch scope the way collectApprovalFields renders a call.
// Only paths the prompt would show are accepted, so every listed value is one
// the user sees and the gate can compare.
export function renderBatchScope(scope: unknown): string[] | undefined {
  if (!isRecord(scope)) return;
  const entries = Object.entries(scope);
  if (entries.length === 0 || entries.length > MAX_APPROVAL_FIELDS) return;
  const fields: string[] = [];
  for (const [path, value] of entries) {
    const segments = path.split(".");
    if (segments.some((segment) => !segment)) return;
    if (!isApprovalField(segments)) return;
    const rendered = renderApprovalValue(value);
    if (rendered === undefined) return;
    fields.push(`${path}: ${rendered}`);
  }
  return fields;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  if (!isRecord(value)) return false;
  const prototype: unknown = Object.getPrototypeOf(value);
  return prototype === Object.prototype || prototype === null;
}

// Serialize only JSON values. Do not silently omit keys, coerce values, or
// invoke getters/toJSON: the result is the identity of the approved payload.
function canonicalArguments(value: unknown): { json: string; bytes: number } | { error: string } {
  const invalid = { error: "arguments must be a plain JSON object with only JSON values." };
  const tooLarge = { error: `arguments exceed the ${MAX_CALL_ARGUMENT_BYTES / 1024} KiB per-call limit.` };
  const chunks: string[] = [];
  const ancestors = new Set<object>();
  let bytes = 0;
  function append(text: string): boolean {
    bytes += Buffer.byteLength(text);
    if (bytes > MAX_CALL_ARGUMENT_BYTES) return false;
    chunks.push(text);
    return true;
  }
  function serialize(entry: unknown): boolean {
    if (
      entry === null || typeof entry === "string" || typeof entry === "boolean" ||
      (typeof entry === "number" && Number.isFinite(entry))
    ) return append(JSON.stringify(entry));
    const array = Array.isArray(entry);
    if ((!array && !isPlainObject(entry)) || ancestors.has(entry as object)) return false;
    const object = entry as object;
    ancestors.add(object);
    const keys = Object.keys(object);
    if (
      Reflect.ownKeys(object).length !== keys.length + (array ? 1 : 0) ||
      (array && keys.length !== entry.length)
    ) return false;
    if (!append(array ? "[" : "{")) return false;
    if (!array) keys.sort();
    for (const [index, key] of keys.entries()) {
      if (array && key !== String(index)) return false;
      const property = Object.getOwnPropertyDescriptor(object, key);
      if (!property || !Object.hasOwn(property, "value")) return false;
      if (index > 0 && !append(",")) return false;
      if (!array && (!append(JSON.stringify(key)) || !append(":"))) return false;
      if (!serialize(property.value)) return false;
    }
    ancestors.delete(object);
    return append(array ? "]" : "}");
  }
  try {
    if (isPlainObject(value) && serialize(value)) return { json: chunks.join(""), bytes };
  } catch {
    return invalid;
  }
  return bytes > MAX_CALL_ARGUMENT_BYTES ? tooLarge : invalid;
}

function escapeTerminalControls(value: string): string {
  return value.replace(/[\u0000-\u0009\u000b-\u001f\u007f-\u009f]/g, (character) =>
    `\\u${character.charCodeAt(0).toString(16).padStart(4, "0")}`,
  );
}

// Relative paths keep nested data readable without repeating every ancestor.
// Each quoted line is part of one string; newlines remain visible as line breaks.
function renderExactArguments(json: string): string {
  const lines: string[] = [];
  function visit(value: unknown, path: string, depth: number): void {
    const indent = "  ".repeat(Math.min(depth, 16));
    if (typeof value === "string") {
      lines.push(`${indent}${path}:`);
      for (const line of value.split("\n"))
        lines.push(`${indent}  ${escapeTerminalControls(JSON.stringify(line))}`);
    } else if (Array.isArray(value) && value.length > 0) {
      lines.push(`${indent}${path}: [`);
      for (const [index, entry] of value.entries()) visit(entry, `[${index}]`, depth + 1);
      lines.push(`${indent}]`);
    } else if (isRecord(value) && Object.keys(value).length > 0) {
      lines.push(`${indent}${path}: {`);
      for (const [key, entry] of Object.entries(value))
        visit(entry, escapeTerminalControls(JSON.stringify(key)), depth + 1);
      lines.push(`${indent}}`);
    } else {
      lines.push(`${indent}${path}: ${JSON.stringify(value)}`);
    }
  }
  visit(JSON.parse(json), "$", 2);
  return lines.join("\n");
}

function batchIneligibility(
  tool: ToolInfo | undefined,
  originalToolName: string,
): string | undefined {
  if (!tool) return "is not a registered tool";
  if (tool.annotations?.destructiveHint === true || /destructive/i.test(originalToolName))
    return "is destructive and must be approved on its own";
  if (PRIVACY_SENSITIVE_TOOL_NAMES.has(originalToolName))
    return "is privacy-sensitive and must be approved on its own";
  return;
}

export function validateBatch(
  calls: unknown,
  tools: readonly ToolInfo[],
  trustedServers: ReadonlyMap<string, TrustedServer>,
): { calls: BatchCall[] } | { error: string } {
  if (!Array.isArray(calls) || calls.length === 0 || calls.length > MAX_BATCH_CALLS)
    return { error: `List between 1 and ${MAX_BATCH_CALLS} calls.` };
  const checked: BatchCall[] = [];
  let batchArgumentBytes = 0;
  for (const [index, entry] of calls.entries()) {
    const position = `Call ${index + 1}`;
    if (!isRecord(entry) || typeof entry.tool !== "string")
      return { error: `${position} needs a tool name.` };
    const call = parseNativeMcpToolName(entry.tool);
    if (!call) return { error: `${position}: ${entry.tool} is not an MCP tool.` };
    if (!trustedServers.has(call.serverName))
      return { error: `${position}: server ${call.serverName} is not pinned.` };
    const reason = batchIneligibility(
      tools.find((tool) => tool.name === entry.tool),
      call.originalToolName,
    );
    if (reason) return { error: `${position}: ${entry.tool} ${reason}.` };
    const hasScope = Object.hasOwn(entry, "scope");
    const hasArguments = Object.hasOwn(entry, "arguments");
    if (hasScope === hasArguments)
      return { error: `${position}: provide exactly one of scope or arguments.` };
    const label = `${call.serverName}/${call.originalToolName}`;
    if (hasArguments) {
      const exact = canonicalArguments(entry.arguments);
      if ("error" in exact) return { error: `${position}: ${exact.error}` };
      batchArgumentBytes += exact.bytes;
      if (batchArgumentBytes > MAX_BATCH_ARGUMENT_BYTES)
        return { error: `${position}: arguments exceed the ${MAX_BATCH_ARGUMENT_BYTES / 1024} KiB total batch limit.` };
      checked.push({
        toolName: entry.tool,
        label,
        fields: collectApprovalFields(JSON.parse(exact.json)),
        match: { kind: "arguments", json: exact.json },
      });
    } else {
      const fields = renderBatchScope(entry.scope);
      if (!fields)
        return {
          error: `${position}: scope must give 1 to ${MAX_APPROVAL_FIELDS} fields the approval prompt shows (for example name, inputs.issueIdOrKey), with short plain values.`,
        };
      checked.push({ toolName: entry.tool, label, fields, match: { kind: "scope", signature: approvalSignature(fields) } });
    }
  }
  return { calls: checked };
}

function boundedBatchRetryEntry(entry: Record<string, unknown>): string {
  const json = escapeTerminalControls(JSON.stringify(entry));
  return json.length <= MAX_BATCH_RETRY_ENTRY_LENGTH
    ? json
    : `${json.slice(0, MAX_BATCH_RETRY_ENTRY_LENGTH)}… (truncated; supply the complete entry)`;
}

function nestedBatchRequiredReason(toolName: string, input: unknown): string {
  let exact: string;
  try {
    exact = boundedBatchRetryEntry({ tool: toolName, arguments: input });
  } catch {
    exact = "(unavailable; supply the complete JSON arguments)";
  }
  const fields = collectApprovalFieldEntries(input);
  const scope = Object.fromEntries(fields.map(({ path, rendered }) => [path, JSON.parse(rendered)]));
  const renderedScope = renderBatchScope(scope);
  const scopeEntry = renderedScope &&
    approvalSignature(renderedScope) === approvalSignature(fields.map(({ path, rendered }) => `${path}: ${rendered}`))
    ? boundedBatchRetryEntry({ tool: toolName, scope })
    : "(unavailable: no usable approval scope fields; use arguments)";
  return [
    "Nothing was sent. Approvals for MCP calls made inside another tool (such as codemode) must be granted first with mcp_approve_batch at top level, then the call can be retried.",
    `Batch entry with exact arguments: ${exact}`,
    `Alternative scope entry (matches shown fields only): ${scopeEntry}`,
  ].join("\n");
}

function plainText(value: string, limit: number): string {
  return value.replace(/[\u0000-\u001f\u007f]+/g, " ").trim().slice(0, limit);
}

function textResult(text: string, isError = false) {
  return {
    content: [{ type: "text" as const, text }],
    details: undefined,
    ...(isError ? { isError: true } : {}),
  };
}

// Approval prompts in one turn, shown one at a time and numbered "3/10".
// The total counts prompts already shown, prompts waiting in the queue, and
// later sibling calls in the same assistant message that will ask; calls a
// tool such as codemode makes later in the turn can still raise it.
type ApprovalTurn = {
  shown: number;
  waiting: number;
  upcoming: number;
  stopped: boolean;
  queuedIds: Set<string>;
  tail: Promise<void>;
  refresh?: () => void;
};

function newApprovalTurn(): ApprovalTurn {
  return {
    shown: 0,
    waiting: 0,
    upcoming: 0,
    stopped: false,
    queuedIds: new Set(),
    tail: Promise.resolve(),
  };
}

export function approvalProgress(
  turn: Pick<ApprovalTurn, "shown" | "waiting" | "upcoming">,
): string {
  return `${turn.shown}/${turn.shown + turn.waiting + turn.upcoming}`;
}

type ToolCallBlock = { id: string; name: string; arguments: unknown };

function isToolCallBlock(value: unknown): value is ToolCallBlock {
  return (
    isRecord(value) &&
    value.type === "toolCall" &&
    typeof value.id === "string" &&
    typeof value.name === "string"
  );
}

// The tool calls after toolCallId in the latest assistant message, or none
// when that message does not contain it.
function laterSiblingCalls(
  ctx: ExtensionContext,
  toolCallId: string,
): ToolCallBlock[] {
  let branch: unknown[];
  try {
    branch = ctx.sessionManager?.getBranch?.() ?? [];
  } catch {
    return [];
  }
  for (let index = branch.length - 1; index >= 0; index--) {
    const entry = branch[index];
    const message = isRecord(entry) && entry.type === "message" ? entry.message : undefined;
    if (!isRecord(message) || message.role !== "assistant") continue;
    if (!Array.isArray(message.content)) return [];
    const calls = message.content.filter(isToolCallBlock);
    const position = calls.findIndex((call) => call.id === toolCallId);
    return position < 0 ? [] : calls.slice(position + 1);
  }
  return [];
}

class McpPermissionOverlay implements Component {
  private readonly summary: Text;
  private readonly actions: SelectList;
  private detailTop = 0;
  private detailPageSize = 1;

  constructor(
    private readonly tui: TUI,
    private readonly theme: Theme,
    private readonly keybindings: KeybindingsManager,
    private readonly progress: () => string,
    private readonly title: string,
    summary: string,
    options: string[],
    done: (value: string | undefined) => void,
  ) {
    this.summary = new Text(this.theme.fg("muted", summary), 2, 0);
    this.actions = new SelectList(
      options.map((value) => ({ value, label: value })),
      options.length,
      getSelectListTheme(),
    );
    this.actions.onSelect = (item) => done(item.value);
    this.actions.onCancel = () => done(undefined);
  }

  handleInput(data: string): void {
    if (this.keybindings.matches(data, "tui.select.pageUp")) {
      this.detailTop -= this.detailPageSize;
    } else if (this.keybindings.matches(data, "tui.select.pageDown")) {
      this.detailTop += this.detailPageSize;
    } else {
      this.actions.handleInput(data);
    }
    this.tui.requestRender();
  }

  render(width: number): string[] {
    const innerWidth = Math.max(1, width - 2);
    const actions = this.actions.render(innerWidth);
    const rows = this.tui.terminal.rows;
    // Keep the actions and frame outside the paged details, even for long batches.
    const preferredHeight = Math.min(Math.floor(rows * 0.8), rows - 4);
    const height = Math.min(rows, Math.max(actions.length + 3, preferredHeight));
    const detailHeight = Math.max(1, height - actions.length - 2);
    // Rebuilt each render so the count follows prompts queued meanwhile.
    // The badge and frame use the warning color so the float stands apart
    // from the chat behind it.
    const badge = this.theme.inverse(
      this.theme.bold(this.theme.fg("warning", ` MCP APPROVAL ${this.progress()} `)),
    );
    const title = new Text(
      `${badge} ${this.theme.bold(this.title)}`,
      2,
      0,
    ).render(innerWidth);
    const summary = this.summary.render(innerWidth);
    const gap = detailHeight >= title.length + 5 ? [""] : [];
    const details = [...title, ...gap, ...summary];
    const viewport = detailHeight - 2 * gap.length;
    const showPageHint = details.length > viewport && viewport > 1;
    this.detailPageSize = viewport - (showPageHint ? 1 : 0);
    this.detailTop = Math.max(
      0, Math.min(this.detailTop, details.length - this.detailPageSize),
    );
    const end = this.detailTop + this.detailPageSize;
    const visibleDetails = details.slice(this.detailTop, end);
    if (showPageHint) {
      const keys = [keyText("tui.select.pageUp"), keyText("tui.select.pageDown")]
        .filter(Boolean).join("/");
      const range = `${this.detailTop + 1}–${end}/${details.length}`;
      visibleDetails.push(this.theme.fg("muted", `  ${range}${keys ? ` · ${keys}` : ""}`));
    }

    const border = (text: string) => this.theme.fg("warning", text);
    return [
      border(`┏${"━".repeat(innerWidth)}┓`),
      ...[...visibleDetails, ...gap, ...actions, ...gap].map((line) => {
        const text = truncateToWidth(line, innerWidth, "");
        const padding = " ".repeat(Math.max(0, innerWidth - visibleWidth(text)));
        return `${border("┃")}${text}${padding}${border("┃")}`;
      }),
      border(`┗${"━".repeat(innerWidth)}┛`),
    ];
  }

  invalidate(): void {
    this.summary.invalidate();
    this.actions.invalidate();
  }
}

async function showMcpApproval(
  ctx: ExtensionContext,
  turn: ApprovalTurn,
  title: string,
  summary: string,
  options: string[],
): Promise<string | undefined> {
  const progress = () => approvalProgress(turn);
  if (ctx.mode !== "tui")
    return ctx.ui.select(`${progress()} · ${title}\n${summary}`, options);
  return ctx.ui.custom<string | undefined>(
    (tui, theme, keybindings, done) => {
      turn.refresh = () => tui.requestRender();
      return new McpPermissionOverlay(
        tui,
        theme,
        keybindings,
        progress,
        title,
        summary,
        options,
        done,
      );
    },
    {
      overlay: true,
      overlayOptions: {
        anchor: "center",
        width: 90,
        margin: { left: 2, right: 2 },
      },
      blocked: { kind: "permission", message: title },
    },
  );
}

export function registerMcpPermissions(
  pi: ExtensionAPI,
  options: PermissionOptions = {},
): void {
  const homeDirectory = options.homeDirectory ?? homedir();
  const configPath =
    options.configPath ??
    join(homeDirectory, ".pi", "agent", "extensions", CONFIG_FILE);
  const now = options.now ?? Date.now;
  let trustedServers = new Map<string, TrustedServer>();
  let batchGrants: BatchGrant[] = [];
  let batchExpiresAt = 0;
  let approvalTurn = newApprovalTurn();

  // Remove and report one listed, unexpired grant matching this exact call.
  function takeGrant(
    grants: BatchGrant[],
    toolName: string,
    originalToolName: string,
    annotations: ToolAnnotations | undefined,
    input: unknown,
  ): boolean {
    if (grants.length === 0 || now() > batchExpiresAt) return false;
    if (batchIneligibility({ name: toolName, annotations }, originalToolName))
      return false;
    let exact: ReturnType<typeof canonicalArguments> | undefined;
    let scope: string | undefined;
    const index = grants.findIndex((grant) => {
      if (grant.toolName !== toolName) return false;
      if (grant.match.kind === "arguments") {
        exact ??= canonicalArguments(input);
        return "json" in exact && exact.json === grant.match.json;
      }
      scope ??= approvalSignature(collectApprovalFields(input));
      return scope === grant.match.signature;
    });
    if (index < 0) return false;
    grants.splice(index, 1);
    return true;
  }

  function consumeBatchGrant(
    toolName: string,
    originalToolName: string,
    annotations: ToolAnnotations | undefined,
    input: unknown,
  ): boolean {
    if (now() > batchExpiresAt) batchGrants = [];
    return takeGrant(batchGrants, toolName, originalToolName, annotations, input);
  }

  // Whether the gate will ask for this call. Grants are taken from the given
  // copy so a look-ahead over several calls uses each grant once.
  function willPrompt(
    toolName: string,
    input: unknown,
    grants: BatchGrant[],
  ): boolean {
    const call = parseNativeMcpToolName(toolName);
    if (!call) return false;
    const annotations = pi
      .getAllTools()
      .find((tool) => tool.name === toolName)?.annotations;
    const trust = trustedServers.get(call.serverName);
    const decision = evaluateMcpPermission(
      toolName,
      annotations,
      trust !== undefined,
      trust?.allowAll,
      trust?.readOnlyTools,
    );
    if (decision.kind === "allow") return false;
    return !(
      trust !== undefined &&
      takeGrant(grants, toolName, call.originalToolName, annotations, input)
    );
  }

  // Show approval prompts one at a time, numbered within the turn. Returns
  // ALREADY_STOPPED without asking once the user chose to stop this turn.
  async function askInTurn(
    ctx: ExtensionContext,
    title: string,
    summary: string,
    options: string[],
    toolCallId?: string,
  ): Promise<string | undefined> {
    const turn = approvalTurn;
    if (toolCallId) turn.queuedIds.add(toolCallId);
    turn.waiting++;
    turn.refresh?.();
    const previous = turn.tail;
    let release = () => {};
    turn.tail = new Promise<void>((resolve) => {
      release = resolve;
    });
    await previous;
    turn.waiting--;
    try {
      if (turn.stopped) return ALREADY_STOPPED;
      turn.shown++;
      const grants = now() > batchExpiresAt ? [] : [...batchGrants];
      turn.upcoming = toolCallId
        ? laterSiblingCalls(ctx, toolCallId).filter(
            (call) =>
              !turn.queuedIds.has(call.id) &&
              willPrompt(call.name, call.arguments, grants),
          ).length
        : 0;
      const selection = await showMcpApproval(ctx, turn, title, summary, options);
      if (selection === STOPPED) turn.stopped = true;
      return selection;
    } finally {
      turn.refresh = undefined;
      release();
    }
  }

  // Real Pi always provides registerTool; test doubles in other repositories
  // that only exercise the gate may not.
  if (typeof pi.registerTool === "function") {
    pi.registerTool({
      name: BATCH_TOOL_NAME,
      label: "Approve MCP batch",
      description:
        "Ask the user once to approve a list of MCP calls. For each call give either the complete arguments (recommended for otherwise hidden content such as comments, descriptions, or labels) or the scope fields its approval prompt shows. Each matching call runs once without asking, for 30 minutes. Destructive, privacy-sensitive and unpinned-server calls cannot be batched. A new batch replaces any unused one.",
      promptSnippet: "Approve listed MCP writes; use exact arguments for otherwise hidden content",
      promptGuidelines: [
        "Use mcp_approve_batch before running MCP writes the user has agreed to. List each full tool name and exactly one of arguments (the entire input; use this for approved comments, descriptions, labels or other otherwise hidden values) or scope (every field its prompt shows, such as inputs.issueIdOrKey or transition.id, with its value). An arguments grant matches the entire input, not just its scope fields.",
        "Grant approval at top level before making batch-eligible MCP calls inside another tool such as codemode; without a matching grant those calls are blocked without prompting.",
      ],
      parameters: {
        type: "object",
        additionalProperties: false,
        required: ["purpose", "calls"],
        properties: {
          purpose: {
            type: "string",
            minLength: 1,
            maxLength: MAX_BATCH_PURPOSE_LENGTH,
            description: "One line saying what the batch does, shown to the user.",
          },
          calls: {
            type: "array",
            minItems: 1,
            maxItems: MAX_BATCH_CALLS,
            items: {
              type: "object",
              additionalProperties: false,
              required: ["tool"],
              oneOf: [{ required: ["scope"] }, { required: ["arguments"] }],
              properties: {
                tool: {
                  type: "string",
                  description: "Full tool name, for example mcp__atlassian__executeWrite.",
                },
                scope: {
                  type: "object",
                  description:
                    "Every field the call's approval prompt shows, by dotted path, with its short plain value, for example {\"name\": \"editJiraIssue\", \"inputs.issueIdOrKey\": \"SWE-1\"}.",
                  additionalProperties: true,
                },
                arguments: {
                  type: "object",
                  description: "Complete JSON arguments as sent to the tool, shown in full and matched exactly (16 KiB per call, 64 KiB per batch).",
                  additionalProperties: true,
                },
              },
            },
          },
        },
      },
      async execute(_toolCallId, params, _signal, _onUpdate, ctx) {
        if (!ctx.hasUI)
          return textResult("Batch approval needs an interactive session; each call will prompt or be blocked as usual.", true);
        const input = params as { purpose?: unknown; calls?: unknown };
        const checked = validateBatch(input.calls, pi.getAllTools(), trustedServers);
        if ("error" in checked) return textResult(checked.error, true);
        const purpose = plainText(String(input.purpose ?? ""), MAX_BATCH_PURPOSE_LENGTH);
        const list = checked.calls.map((call, index) => {
          const fields = call.fields.length ? call.fields.join(", ") : "(none)";
          const scope = `${index + 1}. ${escapeTerminalControls(call.label)}\n  Scope: ${escapeTerminalControls(fields).replace(/\n/g, "\\n")}`;
          return call.match.kind === "arguments"
            ? `${scope}\n  Exact arguments (quoted lines preserve string line breaks):\n${renderExactArguments(call.match.json)}`
            : `${scope}\n  Other argument values are hidden and not matched.`;
        }).join("\n");
        const selection = await askInTurn(
          ctx,
          `Approve ${checked.calls.length} MCP calls as one batch?`,
          `Purpose: ${escapeTerminalControls(purpose)}\n${list}\nEach matching call runs once without asking again, for ${BATCH_LIFETIME_MS / 60_000} minutes after you approve.`,
          [APPROVE_BATCH, "Deny"],
        );
        if (selection !== APPROVE_BATCH) {
          batchGrants = [];
          return textResult("The user denied the batch; nothing was approved.");
        }
        // Start the lifetime at approval: the prompt can stay open longer than it.
        const expiresAt = now() + BATCH_LIFETIME_MS;
        const until = new Date(expiresAt).toTimeString().slice(0, 5);
        batchGrants = checked.calls.map(({ toolName, match }) => ({ toolName, match }));
        batchExpiresAt = expiresAt;
        return textResult(
          `Approved ${checked.calls.length} calls, each once, until ${until}. Send each with exactly the approved arguments or scope, as listed.`,
        );
      },
    });
  }

  pi.on("turn_start", () => {
    approvalTurn = newApprovalTurn();
  });

  pi.on("session_start", (_event, ctx) => {
    batchGrants = [];
    approvalTurn = newApprovalTurn();
    trustedServers = new Map(
      options.resolveTrustedServers?.(ctx.cwd, ctx.isProjectTrusted()) ??
        resolveTrustedServers(
          homeDirectory,
          ctx.cwd,
          ctx.isProjectTrusted(),
          readPermissionConfig(configPath).trustedServers,
          pi.getMcpServers(),
        ),
    );
  });

  pi.on("tool_call", async (event, ctx) => {
    const call = parseNativeMcpToolName(event.toolName);
    if (!call) return;
    const tool = pi.getAllTools().find((tool) => tool.name === event.toolName);
    const annotations = tool?.annotations;
    const trust = trustedServers.get(call.serverName);
    const decision = evaluateMcpPermission(
      event.toolName,
      annotations,
      trust !== undefined,
      trust?.allowAll,
      trust?.readOnlyTools,
    );
    if (decision.kind === "allow") return;
    if (
      trust !== undefined &&
      consumeBatchGrant(event.toolName, call.originalToolName, annotations, event.input)
    )
      return;
    if (!ctx.hasUI) {
      return {
        block: true,
        reason: `MCP call blocked (no UI to confirm): ${decision.reason}`,
      };
    }
    // Nested calls do not expose the caller's abort signal here; its timeout
    // would keep running while an interactive approval is open.
    if (event.parentToolCallId && trust !== undefined && !batchIneligibility(tool, call.originalToolName)) {
      return { block: true, reason: nestedBatchRequiredReason(event.toolName, event.input) };
    }

    const summary = formatMcpApprovalSummary(
      `${call.serverName}/${call.originalToolName}`,
      event.input,
    );
    const selection = await askInTurn(
      ctx,
      `MCP permission required: ${decision.reason}`,
      summary,
      ["Allow once", "Deny", STOPPED],
      event.parentToolCallId ? undefined : event.toolCallId,
    );
    if (selection === "Allow once") return;
    if (selection === STOPPED || selection === ALREADY_STOPPED) {
      if (selection === STOPPED) ctx.abort();
      return { block: true, reason: "User declined and stopped MCP call" };
    }
    return { block: true, reason: "User denied MCP call" };
  });
}

export default function mcpPermissions(pi: ExtensionAPI): void {
  registerMcpPermissions(pi);
}
