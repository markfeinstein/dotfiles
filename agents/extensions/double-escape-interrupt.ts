import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// `app.interrupt` is moved off Escape so a single stray Escape does not stop a
// run. Two Escapes in quick succession still interrupt, the same way the
// built-in interrupt does (queued messages go back to the editor).
const DOUBLE_PRESS_MS = 500;

// Kitty reports Caps Lock and Num Lock as modifier bits; ignore them.
const LOCK_BITS = 64 | 128;
const KITTY_ESCAPE = /^\x1b\[27(?:;(\d+)(?::(\d+))?)?u$/u;

export function isEscapePress(data: string): boolean {
  if (data === "\x1b" || data === "\x1b[27;1;27~") return true;
  const match = KITTY_ESCAPE.exec(data);
  if (!match) return false;
  const modifiers = Number(match[1] ?? "1") - 1;
  const event = match[2] ?? "1";
  return (modifiers & ~LOCK_BITS) === 0 && event === "1";
}

// Kitty key repeat (2) and release (3) events, which should not reset a pair.
function isRepeatOrRelease(data: string): boolean {
  return /^\x1b\[[\d;]*:[23][u~A-Z]$/u.test(data);
}

export interface DoubleEscapeDeps {
  isIdle: () => boolean;
  abort: () => void;
  now?: () => number;
}

export function createDoubleEscapeHandler({ isIdle, abort, now = Date.now }: DoubleEscapeDeps) {
  let lastEscape: number | undefined;
  return (data: string): { consume: true } | undefined => {
    if (!isEscapePress(data)) {
      if (!isRepeatOrRelease(data)) lastEscape = undefined;
      return undefined;
    }
    const time = now();
    const previous = lastEscape;
    lastEscape = time;
    if (isIdle() || previous === undefined || time - previous > DOUBLE_PRESS_MS) return undefined;
    lastEscape = undefined;
    abort();
    return { consume: true };
  };
}

export default function doubleEscapeInterrupt(pi: ExtensionAPI) {
  let unsubscribe: (() => void) | undefined;
  pi.on("session_start", (_event, ctx) => {
    if (!ctx.hasUI) return;
    unsubscribe?.();
    unsubscribe = ctx.ui.onTerminalInput(
      createDoubleEscapeHandler({ isIdle: () => ctx.isIdle(), abort: () => ctx.abort() }),
    );
  });
  pi.on("session_shutdown", () => {
    unsubscribe?.();
    unsubscribe = undefined;
  });
}
