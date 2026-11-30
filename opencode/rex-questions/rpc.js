import { Rpc } from "@opencode/plugin/rpc";

export const RexQuestions = Rpc.define({
  id: "rex-questions",
  methods: {
    claim: {
      input: {
        type: "object",
        properties: { formID: { type: "string" } },
        required: ["formID"],
        additionalProperties: false,
      },
      output: {
        type: "object",
        properties: { acquired: { type: "boolean" } },
        required: ["acquired"],
        additionalProperties: false,
      },
    },
  },
  events: {},
});
