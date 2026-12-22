import assert from "node:assert/strict";
import { mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import hashEdit, { applyHashEdits, formatHashRead, lineHash } from "./hash-edit.ts";

const source = "alpha\nbeta\ngamma\n";

function hashes(...lines: string[]): string[] {
  return lines.map((line, index) => lineHash(index + 1, line));
}

test("line hashes are stable and line-number bound", () => {
  assert.equal(lineHash(1, "alpha"), lineHash(1, "alpha"));
  assert.notEqual(lineHash(1, "alpha"), lineHash(2, "alpha"));
  assert.notEqual(lineHash(1, "alpha"), lineHash(1, "beta"));
});

test("formatHashRead returns numbered hash anchors and bounded output", () => {
  const output = formatHashRead("demo.txt", source, 2, 1);
  assert.match(output, /^# demo\.txt/m);
  assert.match(output, new RegExp(`^000002 ${lineHash(2, "beta")} ${JSON.stringify("beta")}$`, "m"));
  assert.match(output, /1 lines omitted/);
});

test("applyHashEdits replaces multiple non-overlapping ranges and preserves EOL", () => {
  const result = applyHashEdits(source, [
    { startLine: 1, endLine: 1, lineHashes: hashes("alpha"), newText: "ALPHA" },
    { startLine: 3, endLine: 3, lineHashes: hashes("x", "x", "gamma").slice(2), newText: "GAMMA\nDELTA" },
  ]);
  assert.equal(result, "ALPHA\nbeta\nGAMMA\nDELTA\n");
});

test("applyHashEdits rejects stale anchors before changing text", () => {
  assert.throws(
    () =>
      applyHashEdits(source, [
        { startLine: 2, endLine: 2, lineHashes: [lineHash(2, "changed")], newText: "BETA" },
      ]),
    /stale hash at line 2/,
  );
  assert.equal(source, "alpha\nbeta\ngamma\n");
});

test("applyHashEdits removes the last line without leaving a phantom newline", () => {
  assert.equal(
    applyHashEdits("last\n", [{ startLine: 1, endLine: 1, lineHashes: hashes("last"), newText: "" }]),
    "",
  );
});

test("line parsing rejects mixed line endings", () => {
  assert.throws(
    () => formatHashRead("mixed.txt", "one\r\ntwo\n", 1, 10),
    /mixed or legacy line endings/,
  );
});

test("applyHashEdits rejects overlapping ranges and incomplete hashes", () => {
  assert.throws(
    () =>
      applyHashEdits(source, [
        { startLine: 1, endLine: 2, lineHashes: hashes("alpha"), newText: "x" },
      ]),
    /one hash for every target line/,
  );
  assert.throws(
    () =>
      applyHashEdits(source, [
        { startLine: 1, endLine: 2, lineHashes: hashes("alpha", "beta"), newText: "x" },
        { startLine: 2, endLine: 3, lineHashes: hashes("x", "beta", "gamma").slice(1), newText: "y" },
      ]),
    /must not overlap/,
  );
});

test("extension registers read and edit tools", () => {
  const tools: Record<string, any> = {};
  hashEdit({ registerTool(tool: any) { tools[tool.name] = tool; } } as any);
  assert.deepEqual(Object.keys(tools).sort(), ["hash_edit", "hash_read"]);
  assert.equal(tools.hash_read.annotations.readOnlyHint, true);
  assert.deepEqual(tools.hash_edit.parameters.required, ["path", "edits"]);
});

test("hash_edit writes only when the file still matches the read snapshot", async () => {
  const root = await mkdtemp(join(tmpdir(), "pi-hash-edit-"));
  const path = join(root, "demo.txt");
  await writeFile(path, source);
  const tools: Record<string, any> = {};
  hashEdit({ registerTool(tool: any) { tools[tool.name] = tool; } } as any);
  const ctx = { cwd: root };
  const readResult = await tools.hash_read.execute("read", { path: "demo.txt" }, undefined, undefined, ctx);
  const betaHash = lineHash(2, "beta");
  assert.match(readResult.content[0].text, new RegExp(betaHash));
  const editResult = await tools.hash_edit.execute(
    "edit",
    { path: "demo.txt", edits: [{ startLine: 2, endLine: 2, lineHashes: [betaHash], newText: "BETA" }] },
    undefined,
    undefined,
    ctx,
  );
  assert.equal(editResult.isError, undefined);
  assert.equal(await readFile(path, "utf8"), "alpha\nBETA\ngamma\n");
});
