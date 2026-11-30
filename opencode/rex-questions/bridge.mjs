import { spawn } from "node:child_process";

const allowedField = new Set(["key", "title", "description", "type", "options", "custom"]);

export function questionFields(form) {
  if (form?.metadata?.kind !== "question" || !form.metadata.tool ||
      typeof form.metadata.tool.messageID !== "string" || typeof form.metadata.tool.id !== "string" ||
      !Array.isArray(form.fields) || form.fields.length === 0 || form.fields.length > 20) return null;
  for (const [index, field] of form.fields.entries()) {
    if (!field || Object.keys(field).some((key) => !allowedField.has(key)) ||
        field.key !== `q${index}` || !["string", "multiselect"].includes(field.type) ||
        typeof field.title !== "string" || typeof field.description !== "string" ||
        field.custom !== true || !Array.isArray(field.options) ||
        field.options.length > 100) return null;
    const values = new Set();
    for (const option of field.options) {
      if (!option || Object.keys(option).some((key) => !["value", "label", "description"].includes(key)) ||
          typeof option.value !== "string" || !option.value || option.label !== option.value ||
          typeof option.description !== "string" || values.has(option.value)) return null;
      values.add(option.value);
    }
    if ([field.title, field.description, ...field.options.flatMap((o) => [o.label, o.description])]
        .some((text) => text.length > 2000)) return null;
  }
  return form.fields;
}

export function rexAsk(args, signal, executable = "rex") {
  return new Promise((resolve) => {
    if (signal.aborted) return resolve({ status: "unavailable" });
    let child;
    try {
      child = spawn(executable, ["--autostart=false", "do", "ask_user", "--args", "-", "--json"],
        { stdio: ["pipe", "pipe", "ignore"], signal });
    } catch {
      return resolve({ status: "unavailable" });
    }
    let output = "";
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", (data) => {
      output += data;
      if (output.length > 65536) child.kill();
    });
    child.on("error", () => resolve({ status: "unavailable" }));
    child.on("close", (code) => {
      if (code !== 0 || signal.aborted) return resolve({ status: "unavailable" });
      try { resolve(JSON.parse(output)); } catch { resolve({ status: "unavailable" }); }
    });
    child.stdin.on("error", () => {});
    child.stdin.end(JSON.stringify(args));
  });
}

export async function answerForm(form, ask, signal) {
  const fields = questionFields(form);
  if (!fields) return { status: "unsupported" };
  const answer = {};
  for (const [index, field] of fields.entries()) {
    if (signal.aborted) return { status: "unavailable" };
    const title = `${fields.length > 1 ? `[${index + 1}/${fields.length}] ` : ""}${field.title}: ${field.description}`;
    const options = field.options.map((o, i) => ({ id: String(i), title: o.label, subtitle: o.description }));
    let result;
    if (options.length === 0) {
      result = await ask({ question: title }, signal);
      if (result.status !== "answered") return result;
      if (typeof result.answer !== "string") return { status: "unsupported" };
      answer[field.key] = field.type === "multiselect" ? [result.answer] : result.answer;
      continue;
    }
    if (field.type === "multiselect") {
      result = await ask({
        question: title, options: [...options, { id: "other", title: "Type your own answer" }], multiple: true,
      }, signal);
      if (result.status !== "answered") return result;
      if (!Array.isArray(result.answer) ||
          result.answer.some((v) => v !== "other" && !options.some((o) => o.id === v)) ||
          new Set(result.answer).size !== result.answer.length) return { status: "unsupported" };
      const values = result.answer.filter((v) => v !== "other").map((v) => field.options[Number(v)].value);
      if (result.answer.includes("other")) {
        const custom = await ask({ question: `${title} — type your own answer` }, signal);
        if (custom.status !== "answered") return custom;
        if (typeof custom.answer !== "string") return { status: "unsupported" };
        if (custom.answer && !values.includes(custom.answer)) values.push(custom.answer);
      }
      answer[field.key] = values;
    } else {
      result = await ask({ question: title, options, allow_other: true }, signal);
      if (result.status !== "answered") return result;
      if (typeof result.answer !== "string") return { status: "unsupported" };
      if (!result.other && !options.some((o) => o.id === result.answer)) return { status: "unsupported" };
      answer[field.key] = result.other ? result.answer : field.options[Number(result.answer)].value;
    }
  }
  return { status: "answered", answer };
}

export function bridge(ctx, claim, ask = rexAsk) {
  const owned = new Map();
  let stopped = false;
  const stops = [
    ctx.data.on("form.created", (event) => {
      const form = event.data.form;
      if (!questionFields(form) || owned.has(form.id)) return;
      void (async () => {
        try {
          const location = event.location ?? ctx.location;
          if (!(await claim(form, location)).acquired || stopped) return;
          const target = { sessionID: form.sessionID, formID: form.id };
          const current = await ctx.client.session.form.get(target);
          if (current.state.status !== "pending" || stopped) return;
          if (owned.has(form.id)) return;
          const controller = new AbortController();
          owned.set(form.id, controller);
          try {
            const result = await answerForm(form, ask, controller.signal);
            if (controller.signal.aborted) return;
            if (result.status === "answered") await ctx.client.session.form.reply({ ...target, answer: result.answer });
            else if (result.status === "cancelled") await ctx.client.session.form.cancel(target);
          } catch {
            // A competing client or unavailable Rex leaves OpenCode in charge.
          } finally {
            owned.delete(form.id);
          }
        } catch {
          // Missing coordinator or a stale form leaves OpenCode in charge.
        }
      })();
    }),
    ...["form.replied", "form.cancelled"].map((type) => ctx.data.on(type, (event) => {
      owned.get(event.data.id)?.abort();
    })),
  ];
  return () => {
    stopped = true;
    for (const stop of stops) stop();
    for (const controller of owned.values()) controller.abort();
  };
}
