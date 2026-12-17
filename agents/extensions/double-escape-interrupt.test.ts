import assert from "node:assert/strict";
import test from "node:test";
import { createDoubleEscapeHandler, isEscapePress } from "./double-escape-interrupt.ts";

test("recognizes Escape presses in legacy, Kitty and modifyOtherKeys encodings", () => {
  for (const data of ["\x1b", "\x1b[27u", "\x1b[27;1u", "\x1b[27;1:1u", "\x1b[27;65u", "\x1b[27;1;27~"]) {
    assert.equal(isEscapePress(data), true, JSON.stringify(data));
  }
  for (const data of ["\x1b[27;1:3u", "\x1b[27;1:2u", "\x1b[27;5u", "\x1bx", "\x1b[A", "a"]) {
    assert.equal(isEscapePress(data), false, JSON.stringify(data));
  }
});

function harness(idle = false) {
  let now = 1000;
  let aborts = 0;
  const state = { idle };
  const handle = createDoubleEscapeHandler({
    isIdle: () => state.idle,
    abort: () => {
      aborts += 1;
    },
    now: () => now,
  });
  return {
    press: (data: string, advance = 0) => {
      now += advance;
      return handle(data);
    },
    aborts: () => aborts,
    state,
  };
}

test("two quick Escapes while working interrupt and swallow the second", () => {
  const h = harness();
  assert.equal(h.press("\x1b"), undefined);
  assert.deepEqual(h.press("\x1b", 200), { consume: true });
  assert.equal(h.aborts(), 1);
});

test("a third Escape starts a new pair", () => {
  const h = harness();
  h.press("\x1b");
  h.press("\x1b", 100);
  assert.equal(h.press("\x1b", 100), undefined);
  assert.equal(h.aborts(), 1);
});

test("slow Escapes, other keys between them, and idle sessions do not interrupt", () => {
  const slow = harness();
  slow.press("\x1b");
  assert.equal(slow.press("\x1b", 600), undefined);
  assert.equal(slow.aborts(), 0);

  const interrupted = harness();
  interrupted.press("\x1b");
  interrupted.press("a", 50);
  assert.equal(interrupted.press("\x1b", 50), undefined);
  assert.equal(interrupted.aborts(), 0);

  const idle = harness(true);
  idle.press("\x1b");
  assert.equal(idle.press("\x1b", 100), undefined);
  assert.equal(idle.aborts(), 0);
});

test("Kitty key releases between presses do not break the pair", () => {
  const h = harness();
  h.press("\x1b[27u");
  h.press("\x1b[27;1:3u", 50);
  assert.deepEqual(h.press("\x1b[27u", 50), { consume: true });
  assert.equal(h.aborts(), 1);
});
