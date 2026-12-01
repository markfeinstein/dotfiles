import { execFileSync } from "node:child_process";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export type RexInspect = (rex: string, block: string) => string;

const inspectBlock: RexInspect = (rex, block) =>
  execFileSync(rex, ["--autostart=false", "block", "inspect", block, "--json"], {
    encoding: "utf8",
    timeout: 3000,
    stdio: ["ignore", "pipe", "ignore"],
  });

/**
 * Rex now exports only REX_BLOCK. A pane's ID also names the session that
 * holds it, but pi-subagents places workers with REX_SESSION and checks that
 * `rex session inspect` reports that exact ID, so the block ID cannot stand
 * in. Resolve the session ID once at load, before anything reads it; tool
 * shells and workers inherit it. A tab moved to another session keeps the
 * old ID until Pi restarts.
 */
export function setRexSession(
  env: NodeJS.ProcessEnv = process.env,
  inspect: RexInspect = inspectBlock,
): void {
  const block = env.REX_BLOCK?.trim();
  if (env.REX_SESSION?.trim() || !block) return;
  const rex = env.REX_BIN_PATH || (env.REX_BIN_DIR ? join(env.REX_BIN_DIR, "rex") : "rex");
  try {
    const session = (JSON.parse(inspect(rex, block)) as { session_id?: unknown }).session_id;
    if (typeof session === "string" && session.startsWith("session:")) env.REX_SESSION = session;
  } catch {
    // Without Rex, leave the environment unchanged; Rex features stay off.
  }
}

export default function rexSession(_pi: ExtensionAPI) {
  setRexSession();
}
