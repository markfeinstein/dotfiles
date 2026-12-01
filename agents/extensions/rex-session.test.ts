import assert from "node:assert/strict";
import test from "node:test";
import { setRexSession, type RexInspect } from "./rex-session.ts";

const reports =
  (output: string, calls: string[][] = []): RexInspect =>
  (rex, block) => {
    calls.push([rex, block]);
    return output;
  };

test("a pane-only environment gets its session from Rex", () => {
  const env: NodeJS.ProcessEnv = { REX_BLOCK: "block:b", REX_BIN_DIR: "/opt/rex" };
  const calls: string[][] = [];
  setRexSession(env, reports(JSON.stringify({ session_id: "session:s" }), calls));
  assert.equal(env.REX_SESSION, "session:s");
  assert.deepEqual(calls, [["/opt/rex/rex", "block:b"]]);
});

test("an existing REX_SESSION is kept and Rex is not called", () => {
  const env: NodeJS.ProcessEnv = { REX_BLOCK: "block:b", REX_SESSION: "session:keep" };
  const calls: string[][] = [];
  setRexSession(env, reports("{}", calls));
  assert.equal(env.REX_SESSION, "session:keep");
  assert.deepEqual(calls, []);
});

test("outside Rex nothing changes", () => {
  const env: NodeJS.ProcessEnv = {};
  const calls: string[][] = [];
  setRexSession(env, reports("{}", calls));
  assert.equal(env.REX_SESSION, undefined);
  assert.deepEqual(calls, []);
});

test("a failed or unexpected Rex answer leaves REX_SESSION unset", () => {
  for (const inspect of [
    reports("not json"),
    reports(JSON.stringify({ session_id: "block:b" })),
    reports(JSON.stringify({})),
    (() => {
      throw new Error("exit 4");
    }) as RexInspect,
  ]) {
    const env: NodeJS.ProcessEnv = { REX_BLOCK: "block:b" };
    setRexSession(env, inspect);
    assert.equal(env.REX_SESSION, undefined);
  }
});
