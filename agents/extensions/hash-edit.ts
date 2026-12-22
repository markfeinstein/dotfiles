import { createHash, randomBytes } from "node:crypto";
import { chmod, lstat, readFile, rename, unlink, writeFile } from "node:fs/promises";
import { isAbsolute, resolve } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

type HashReadParams = {
  path?: unknown;
  startLine?: unknown;
  maxLines?: unknown;
};

type HashEditHunk = {
  startLine?: unknown;
  endLine?: unknown;
  lineHashes?: unknown;
  newText?: unknown;
};

type ValidatedHunk = {
  startLine: number;
  endLine: number;
  lineHashes: string[];
  newText: string;
};

type HashEditParams = {
  path?: unknown;
  edits?: unknown;
};

type ParsedText = {
  lines: string[];
  eol: "\n" | "\r\n";
  trailingNewline: boolean;
};

type FileSnapshot = {
  path: string;
  text: string;
  mode: number;
};

const DEFAULT_MAX_LINES = 200;
const MAX_LINES = 500;
const HASH_LENGTH = 12;

function textResult(text: string, isError = false, details?: unknown) {
  return {
    content: [{ type: "text" as const, text }],
    details,
    ...(isError ? { isError: true } : {}),
  };
}

function errorResult(error: unknown) {
  const message = error instanceof Error ? error.message : String(error);
  return textResult(`Hash edit failed: ${message}`, true);
}

function requirePath(value: unknown): string {
  if (typeof value !== "string" || value.trim() === "") {
    throw new Error("path must be a non-empty string");
  }
  return value;
}

function positiveInteger(value: unknown, name: string, defaultValue?: number): number {
  if (value === undefined && defaultValue !== undefined) return defaultValue;
  if (!Number.isInteger(value) || Number(value) < 1) {
    throw new Error(`${name} must be a positive integer`);
  }
  return Number(value);
}

function parseText(text: string): ParsedText {
  if (text.includes("\0")) throw new Error("binary files are not supported");
  const hasCrlf = text.includes("\r\n");
  const withoutCrlf = text.replaceAll("\r\n", "");
  if (withoutCrlf.includes("\r") || (hasCrlf && withoutCrlf.includes("\n"))) {
    throw new Error("mixed or legacy line endings are not supported");
  }
  const eol = hasCrlf ? "\r\n" : "\n";
  const normalized = text.replaceAll("\r\n", "\n");
  const trailingNewline = normalized.endsWith("\n");
  const lines = normalized === "" ? [] : normalized.split("\n");
  if (trailingNewline) lines.pop();
  return { lines, eol, trailingNewline };
}

function renderText(parsed: ParsedText): string {
  const body = parsed.lines.join("\n");
  return body.replaceAll("\n", parsed.eol) + (parsed.trailingNewline && parsed.lines.length > 0 ? parsed.eol : "");
}

export function lineHash(lineNumber: number, line: string): string {
  return createHash("sha256")
    .update(`${lineNumber}\0${line}`, "utf8")
    .digest("hex")
    .slice(0, HASH_LENGTH);
}

function replacementLines(newText: string): string[] {
  const normalized = newText.replaceAll("\r\n", "\n");
  if (normalized.includes("\r")) throw new Error("newText contains legacy or mixed line endings");
  if (normalized === "") return [];
  const lines = normalized.split("\n");
  if (normalized.endsWith("\n")) lines.pop();
  return lines;
}

export function formatHashRead(path: string, text: string, startLine: number, maxLines: number): string {
  const parsed = parseText(text);
  if (startLine > parsed.lines.length && parsed.lines.length > 0) {
    throw new Error(`startLine ${startLine} is beyond the end of the file (${parsed.lines.length} lines)`);
  }
  if (parsed.lines.length === 0) return [`# ${path}`, "# Empty file; there are no line hashes."].join("\n");
  const endLine = Math.min(parsed.lines.length, startLine + maxLines - 1);
  const rows = [];
  for (let lineNumber = startLine; lineNumber <= endLine; lineNumber += 1) {
    const line = parsed.lines[lineNumber - 1];
    rows.push(`${String(lineNumber).padStart(6, "0")} ${lineHash(lineNumber, line)} ${JSON.stringify(line)}`);
  }
  const omitted = Math.max(0, parsed.lines.length - endLine);
  return [
    `# ${path}`,
    `# Lines ${startLine}-${endLine} of ${parsed.lines.length}; use the hashes in order with hash_edit.`,
    ...rows,
    ...(omitted > 0 ? [`# ${omitted} lines omitted; call hash_read with startLine ${endLine + 1}.`] : []),
  ].join("\n");
}

function validateHunks(parsed: ParsedText, rawEdits: unknown): ValidatedHunk[] {
  if (!Array.isArray(rawEdits) || rawEdits.length === 0) {
    throw new Error("edits must be a non-empty array");
  }
  const edits = rawEdits.map((raw, index) => {
    if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
      throw new Error(`edits[${index}] must be an object`);
    }
    const hunk = raw as HashEditHunk;
    const startLine = positiveInteger(hunk.startLine, `edits[${index}].startLine`);
    const endLine = positiveInteger(hunk.endLine, `edits[${index}].endLine`);
    if (endLine < startLine) throw new Error(`edits[${index}] has endLine before startLine`);
    if (endLine > parsed.lines.length) {
      throw new Error(`edits[${index}] ends at line ${endLine}, but the file has ${parsed.lines.length} lines`);
    }
    if (!Array.isArray(hunk.lineHashes) || hunk.lineHashes.length !== endLine - startLine + 1) {
      throw new Error(`edits[${index}].lineHashes must contain one hash for every target line`);
    }
    if (!hunk.lineHashes.every((hash) => typeof hash === "string" && /^[0-9a-f]{12}$/i.test(hash))) {
      throw new Error(`edits[${index}].lineHashes must contain ${HASH_LENGTH}-character hexadecimal hashes`);
    }
    if (typeof hunk.newText !== "string") throw new Error(`edits[${index}].newText must be a string`);
    for (let offset = 0; offset <= endLine - startLine; offset += 1) {
      const expected = String(hunk.lineHashes[offset]).toLowerCase();
      const actual = lineHash(startLine + offset, parsed.lines[startLine + offset - 1]);
      if (expected !== actual) {
        throw new Error(
          `stale hash at line ${startLine + offset}: expected ${expected}, current ${actual}; reread with hash_read`,
        );
      }
    }
    return {
      startLine,
      endLine,
      lineHashes: hunk.lineHashes.map((hash) => String(hash).toLowerCase()),
      newText: hunk.newText,
    };
  });

  const ordered = [...edits].sort((a, b) => Number(a.startLine) - Number(b.startLine));
  for (let index = 1; index < ordered.length; index += 1) {
    if (Number(ordered[index].startLine) <= Number(ordered[index - 1].endLine)) {
      throw new Error("edits must not overlap");
    }
  }
  return ordered;
}

export function applyHashEdits(text: string, rawEdits: unknown): string {
  const parsed = parseText(text);
  const edits = validateHunks(parsed, rawEdits);
  for (let index = edits.length - 1; index >= 0; index -= 1) {
    const edit = edits[index];
    const start = Number(edit.startLine) - 1;
    const count = Number(edit.endLine) - start;
    parsed.lines.splice(start, count, ...replacementLines(String(edit.newText)));
  }
  return renderText(parsed);
}

async function readSnapshot(target: string): Promise<FileSnapshot> {
  const metadata = await lstat(target);
  if (metadata.isSymbolicLink()) throw new Error("symbolic links are not supported");
  if (!metadata.isFile()) throw new Error("path is not a regular file");
  const text = await readFile(target, "utf8");
  const afterRead = await lstat(target);
  if (afterRead.isSymbolicLink() || afterRead.mtimeMs !== metadata.mtimeMs || afterRead.size !== metadata.size) {
    throw new Error("file changed while it was being read; retry with hash_read");
  }
  return { path: target, text, mode: metadata.mode & 0o7777 };
}

async function writeSnapshot(snapshot: FileSnapshot, nextText: string): Promise<void> {
  const current = await readFile(snapshot.path, "utf8");
  if (current !== snapshot.text) throw new Error("file changed since hash_read; retry with hash_read");
  const temporary = `${snapshot.path}.pi-hash-edit-${process.pid}-${randomBytes(6).toString("hex")}`;
  try {
    await writeFile(temporary, nextText, { encoding: "utf8", mode: snapshot.mode });
    await chmod(temporary, snapshot.mode);
    await rename(temporary, snapshot.path);
  } finally {
    await unlink(temporary).catch(() => undefined);
  }
}

function targetPath(ctx: ExtensionContext, value: unknown): string {
  const requested = requirePath(value);
  return isAbsolute(requested) ? requested : resolve(ctx.cwd, requested);
}

export default function hashEdit(pi: ExtensionAPI) {
  pi.registerTool({
    name: "hash_read",
    label: "Hash read",
    description:
      "Read a file as numbered lines with version-bound hashes for use with hash_edit. Use this before every hash_edit call; reread after a stale-hash error.",
    promptSnippet: "Read lines with hashes before an anchored edit",
    promptGuidelines: [
      "Call hash_read before hash_edit and copy every target line hash exactly, in order.",
      "Use 1-based inclusive startLine and endLine values from hash_read.",
      "If hash_edit reports a stale hash, call hash_read again instead of guessing or retrying the old edit.",
    ],
    annotations: { readOnlyHint: true },
    parameters: {
      type: "object",
      additionalProperties: false,
      required: ["path"],
      properties: {
        path: { type: "string", minLength: 1, description: "Project-relative or absolute file path." },
        startLine: { type: "integer", minimum: 1, description: "First 1-based line to return; defaults to 1." },
        maxLines: { type: "integer", minimum: 1, maximum: MAX_LINES, description: "Maximum lines to return; defaults to 200." },
      },
    },
    async execute(_toolCallId, params, _signal, _onUpdate, ctx) {
      try {
        const input = params as HashReadParams;
        const startLine = positiveInteger(input.startLine, "startLine", 1);
        const maxLines = positiveInteger(input.maxLines, "maxLines", DEFAULT_MAX_LINES);
        if (maxLines > MAX_LINES) throw new Error(`maxLines cannot exceed ${MAX_LINES}`);
        const target = targetPath(ctx, input.path);
        const snapshot = await readSnapshot(target);
        return textResult(formatHashRead(input.path as string, snapshot.text, startLine, maxLines), false, {
          path: target,
          startLine,
          maxLines,
        });
      } catch (error) {
        return errorResult(error);
      }
    },
  });

  pi.registerTool({
    name: "hash_edit",
    label: "Hash edit",
    description:
      "Apply one or more anchored edits only when every target line still has the exact hash returned by hash_read. Writes atomically and refuses stale or overlapping edits.",
    promptSnippet: "Apply edits guarded by hash_read line anchors",
    promptGuidelines: [
      "Use hash_read immediately before hash_edit; never invent or reuse hashes from an older file version.",
      "lineHashes must contain one hash per target line, in order. A single trailing newline in newText is treated as its line terminator, not an extra blank line.",
      "Use an empty newText to delete the target range. On any stale-hash error, reread and regenerate the complete edit.",
    ],
    parameters: {
      type: "object",
      additionalProperties: false,
      required: ["path", "edits"],
      properties: {
        path: { type: "string", minLength: 1, description: "Project-relative or absolute file path." },
        edits: {
          type: "array",
          minItems: 1,
          maxItems: 100,
          description: "Non-overlapping edits against the exact version returned by hash_read.",
          items: {
            type: "object",
            additionalProperties: false,
            required: ["startLine", "endLine", "lineHashes", "newText"],
            properties: {
              startLine: { type: "integer", minimum: 1, description: "First 1-based line to replace." },
              endLine: { type: "integer", minimum: 1, description: "Last 1-based line to replace, inclusive." },
              lineHashes: {
                type: "array",
                minItems: 1,
                maxItems: 5000,
                items: { type: "string", pattern: "^[0-9a-fA-F]{12}$" },
                description: "One 12-character hash from hash_read for each target line, in order.",
              },
              newText: { type: "string", description: "Replacement text; an empty string deletes the range." },
            },
          },
        },
      },
    },
    async execute(_toolCallId, params, _signal, _onUpdate, ctx) {
      try {
        const input = params as HashEditParams;
        const target = targetPath(ctx, input.path);
        const snapshot = await readSnapshot(target);
        const nextText = applyHashEdits(snapshot.text, input.edits);
        await writeSnapshot(snapshot, nextText);
        const editCount = Array.isArray(input.edits) ? input.edits.length : 0;
        return textResult(
          `Applied ${editCount} hash-anchored edit${editCount === 1 ? "" : "s"} to ${input.path as string}.`,
          false,
          { path: target, editCount },
        );
      } catch (error) {
        return errorResult(error);
      }
    },
  });
}
