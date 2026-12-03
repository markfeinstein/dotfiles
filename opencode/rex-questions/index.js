import { Plugin } from "@opencode/plugin";
import { RexQuestions } from "./rpc.js";

// Claims span location plugin instances. A failed picker is not retried
// automatically, so another client cannot open a duplicate after a race.
const claims = globalThis[Symbol.for("rex.questions.claims")] ??= new Map();
const lifetime = 24 * 60 * 60 * 1000;

export default Plugin.define({
  id: "rex.questions",
  async setup(ctx) {
    await ctx.rpc.register(RexQuestions, {
      claim: async ({ formID }) => {
        const now = Date.now();
        for (const [id, until] of claims) if (until <= now) claims.delete(id);
        if (claims.has(formID) || claims.size >= 10000) return { acquired: false };
        claims.set(formID, now + lifetime);
        return { acquired: true };
      },
    });
  },
});
