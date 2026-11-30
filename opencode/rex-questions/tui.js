import { Plugin } from "@opencode/plugin/tui";
import { RexQuestions } from "./rpc.js";
import { bridge } from "./bridge.mjs";

export default Plugin.define({
  id: "rex.questions.tui",
  setup(ctx) {
    if (!process.env.REX_BLOCK) return;
    return bridge(ctx, (form, location) =>
      ctx.client.rpc(RexQuestions).claim({ formID: form.id }, { location }));
  },
});
