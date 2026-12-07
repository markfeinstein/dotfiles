import {
  getSelectListTheme,
  type ExtensionAPI,
  type ExtensionContext,
  type KeybindingsManager,
  type Theme,
} from "@earendil-works/pi-coding-agent";
import {
  Container,
  Input,
  SelectList,
  Spacer,
  Text,
  truncateToWidth,
  visibleWidth,
  type Component,
  type SelectItem,
  type TUI,
} from "@earendil-works/pi-tui";

type ThinkingLevel =
  | "off"
  | "minimal"
  | "low"
  | "medium"
  | "high"
  | "xhigh"
  | "max";

type Model = Awaited<
  ReturnType<ExtensionContext["modelRegistry"]["getAvailable"]>
>[number];

interface ModelChoice {
  model: Model;
  providerName: string;
  thinkingLevel?: ThinkingLevel;
  current: boolean;
  exactPreset: boolean;
  default: boolean;
}

const MAX_VISIBLE_ITEMS = 12;
const MAX_FILTER_LENGTH = 120;
const MODEL_LIST_LAYOUT = {
  minPrimaryColumnWidth: 24,
  maxPrimaryColumnWidth: 24,
};
const THINKING_ICON = "\u{f09d1}";
const IMAGE_ICON = "\uf03e";
const GENERIC_PROVIDER_ICON = "\uec19";
const PROVIDER_ICONS: Record<string, string> = {
  github: "\uf09b",
  "github-copilot": "\uf09b",
  copilot: "\uf09b",
  openai: "\uec81",
  "openai-codex": "\uec81",
  anthropic: "\uec82",
  "claude-code": "\uec82",
};

function getModelListTheme() {
  return {
    ...getSelectListTheme(),
    scrollInfo: () => "",
  };
}

function formatTokens(value: number): string {
  if (!Number.isFinite(value) || value < 0) return "—";
  if (value >= 1_000_000) {
    return `${(value / 1_000_000).toFixed(value % 1_000_000 ? 2 : 0)}M`;
  }
  if (value >= 1_000) {
    return `${(value / 1_000).toFixed(value % 1_000 ? 1 : 0)}K`;
  }
  return String(value);
}

function formatPrice(value: number): string {
  if (!Number.isFinite(value) || value < 0) return "—";
  if (Number.isInteger(value)) return `$${value}`;
  return `$${value.toFixed(3).replace(/0+$/, "").replace(/\.$/, "")}`;
}

function modelRef(choice: ModelChoice): string {
  return `${choice.model.provider}/${choice.model.id}`;
}

function modelName(choice: ModelChoice): string {
  return choice.model.name || choice.model.id;
}

function modelSearchText(choice: ModelChoice): string {
  return [
    choice.model.provider,
    choice.providerName,
    choice.model.id,
    modelName(choice),
    modelRef(choice),
  ]
    .join(" ")
    .toLowerCase();
}

function marker(choice: ModelChoice): string {
  if (choice.current) return "✓ ";
  if (choice.exactPreset) return "◆ ";
  if (choice.default) return "★ ";
  return "  ";
}

function providerIcon(provider: string): string {
  const normalized = provider.toLowerCase().replace(/[\s_]+/g, "-");
  return PROVIDER_ICONS[normalized] || GENERIC_PROVIDER_ICON;
}

function fitMetadata(value: string, width: number): string {
  const text = truncateToWidth(value, width, "");
  return text + " ".repeat(Math.max(0, width - visibleWidth(text)));
}

function modelDescription(choice: ModelChoice): string {
  const model = choice.model;
  const abilities = [
    model.reasoning ? THINKING_ICON : " ",
    model.input.includes("image") ? IMAGE_ICON : " ",
  ].join(" ");
  const context = `${formatTokens(model.contextWindow)} ctx`;
  const output = `${formatTokens(model.maxTokens)} out`;
  const price = `${formatPrice(model.cost.input)}/${formatPrice(model.cost.output)}`;
  return [
    `${providerIcon(model.provider)} ${fitMetadata(context, 9)}`,
    fitMetadata(output, 8),
    fitMetadata(abilities, 4),
    price,
  ].join("   ");
}

async function modelChoices(
  pi: ExtensionAPI,
  ctx: ExtensionContext,
): Promise<ModelChoice[]> {
  const available = await ctx.modelRegistry.getAvailable();
  const availableByKey = new Map(
    available.map((model) => [`${model.provider}\0${model.id}`, model] as const),
  );
  const settings = pi.getSettings();
  const scoped = ctx.scopedModels.length > 0;
  const scopedCandidates = scoped
    ? ctx.scopedModels.flatMap(({ model, thinkingLevel }) => {
        const refreshed = availableByKey.get(`${model.provider}\0${model.id}`);
        return refreshed ? [{ model: refreshed, thinkingLevel }] : [];
      })
    : [];
  const candidates =
    scopedCandidates.length > 0
      ? scopedCandidates
      : available.map((model) => ({ model, thinkingLevel: undefined }));

  return candidates
    .map(({ model, thinkingLevel }) => ({
      model,
      providerName: ctx.modelRegistry.getProviderDisplayName(model.provider),
      thinkingLevel,
      current:
        ctx.model?.provider === model.provider && ctx.model?.id === model.id,
      exactPreset:
        ctx.model?.provider === model.provider &&
        ctx.model?.id === model.id &&
        thinkingLevel !== undefined &&
        thinkingLevel === ctx.thinkingLevel,
      default:
        settings.defaultProvider === model.provider &&
        settings.defaultModel === model.id,
    }))
    .sort(
      (a, b) =>
        Number(b.exactPreset) - Number(a.exactPreset) ||
        Number(b.current) - Number(a.current) ||
        Number(b.default) - Number(a.default) ||
        modelName(a).localeCompare(modelName(b)),
    );
}

class RoundedBorder implements Component {
  constructor(
    private readonly content: Component,
    private readonly color: (text: string) => string,
  ) {}

  render(width: number): string[] {
    const innerWidth = Math.max(1, width - 2);
    const lines = this.content.render(innerWidth);
    return [
      this.color(`╭${"─".repeat(innerWidth)}╮`),
      ...lines.map((line) => {
        const rendered = truncateToWidth(line, innerWidth, "");
        const padding = " ".repeat(
          Math.max(0, innerWidth - visibleWidth(rendered)),
        );
        return `${this.color("│")}${rendered}${padding}${this.color("│")}`;
      }),
      this.color(`╰${"─".repeat(innerWidth)}╯`),
    ];
  }

  invalidate(): void {
    this.content.invalidate();
  }
}

class RoundedInput implements Component {
  constructor(
    private readonly input: Input,
    private readonly color: (text: string) => string,
    private readonly count: number,
  ) {}

  render(width: number): string[] {
    const innerWidth = Math.max(1, width - 2);
    const countText = String(this.count);
    const inputWidth = Math.max(1, innerWidth - countText.length - 2);
    const line = truncateToWidth(
      this.input.render(inputWidth)[0] ?? "",
      inputWidth,
      "",
    );
    const padding = " ".repeat(
      Math.max(0, inputWidth - visibleWidth(line)),
    );
    const gap = " ".repeat(
      Math.max(1, innerWidth - inputWidth - countText.length),
    );
    return [
      this.color(`╭${"─".repeat(innerWidth)}╮`),
      `${this.color("│")}${line}${padding}${gap}${countText}${this.color("│")}`,
      this.color(`╰${"─".repeat(innerWidth)}╯`),
    ];
  }

  invalidate(): void {
    this.input.invalidate();
  }
}

class ModelPickerView implements Component {
  private content = new Container();
  private panel: RoundedBorder;
  private list: SelectList;
  private readonly input: Input;
  private filter = "";

  constructor(
    private readonly tui: TUI,
    private readonly theme: Theme,
    private readonly keybindings: KeybindingsManager,
    private readonly choices: ModelChoice[],
    private readonly done: (value: string | undefined) => void,
  ) {
    this.input = new Input({ prompt: "Model: " });
    this.input.focused = true;
    this.list = new SelectList([], 1, getModelListTheme());
    this.panel = new RoundedBorder(this.content, (text) =>
      this.theme.fg("border", text),
    );
    this.rebuild();
  }

  private rebuild(): void {
    const query = this.filter.toLowerCase();
    const matches = this.choices.filter((choice) =>
      modelSearchText(choice).includes(query),
    );
    const items: SelectItem[] = matches.map((choice) => ({
      value: modelRef(choice),
      label: `${marker(choice)}${modelName(choice)}`,
      description: modelDescription(choice),
    }));

    this.list = new SelectList(
      items,
      Math.min(MAX_VISIBLE_ITEMS, Math.max(items.length, 1)),
      getModelListTheme(),
      MODEL_LIST_LAYOUT,
    );
    this.list.onSelect = (item) => this.done(item.value);
    this.list.onCancel = () => this.done(undefined);

    this.content = new Container();
    this.content.addChild(
      new RoundedInput(
        this.input,
        (text) => this.theme.fg("border", text),
        matches.length,
      ),
    );
    this.content.addChild(new Spacer(1));
    this.content.addChild(this.list);
    this.content.addChild(new Spacer(1));
    this.panel = new RoundedBorder(this.content, (text) =>
      this.theme.fg("border", text),
    );
  }

  handleInput(data: string): void {
    if (this.keybindings.matches(data, "tui.select.cancel")) {
      this.done(undefined);
      return;
    }
    if (this.keybindings.matches(data, "tui.select.confirm")) {
      const selected = this.list.getSelectedItem();
      this.done(selected?.value);
      return;
    }
    if (
      this.keybindings.matches(data, "tui.select.up") ||
      this.keybindings.matches(data, "tui.select.down") ||
      this.keybindings.matches(data, "tui.select.pageUp") ||
      this.keybindings.matches(data, "tui.select.pageDown")
    ) {
      this.list.handleInput(data);
      this.tui.requestRender();
      return;
    }

    const before = this.input.getValue();
    this.input.handleInput(data);
    const after = this.input.getValue().slice(0, MAX_FILTER_LENGTH);
    if (after !== this.input.getValue()) this.input.setValue(after);
    if (after !== before) {
      this.filter = after;
      this.rebuild();
    }
    this.tui.requestRender();
  }

  render(width: number): string[] {
    return this.panel.render(width);
  }

  invalidate(): void {
    this.panel.invalidate();
  }
}

async function showModelPicker(pi: ExtensionAPI, ctx: ExtensionContext): Promise<void> {
  if (ctx.mode !== "tui" || !ctx.hasUI) {
    ctx.ui.notify("The Pi model picker requires interactive mode", "warning");
    return;
  }
  if (!ctx.isIdle()) {
    ctx.ui.notify("Finish the current Pi turn before changing models", "warning");
    return;
  }

  const choices = await modelChoices(pi, ctx);
  if (choices.length === 0) {
    ctx.ui.notify("Pi has no authenticated models available", "warning");
    return;
  }

  const selected = await ctx.ui.custom<string | undefined>(
    (tui, theme, keybindings, done) =>
      new ModelPickerView(tui, theme, keybindings, choices, done),
    {
      overlay: true,
      overlayOptions: {
        anchor: "center",
        width: 90,
        maxHeight: "80%",
        margin: 2,
      },
      blocked: { kind: "question", message: "Pick a Pi model" },
    },
  );
  if (!selected) return;

  const choice = choices.find((candidate) => modelRef(candidate) === selected);
  if (!choice) return;
  const model = ctx.modelRegistry.find(choice.model.provider, choice.model.id);
  if (!model || !(await pi.setModel(model))) {
    ctx.ui.notify(`Unable to select ${selected}`, "error");
    return;
  }
  if (choice.thinkingLevel !== undefined) {
    pi.setThinkingLevel(choice.thinkingLevel);
  }
  ctx.ui.notify(`Model: ${selected}`, "info");
}

export default function rexModelPicker(pi: ExtensionAPI): void {
  const description = "Choose a model in a floating Pi picker";
  let pickerActive = false;
  const open = async (ctx: ExtensionContext): Promise<void> => {
    if (pickerActive) return;
    pickerActive = true;
    try {
      await showModelPicker(pi, ctx);
    } finally {
      pickerActive = false;
    }
  };

  // Rex forwards cmd+m as this key instead of submitting a slash command.
  pi.registerShortcut("super+m", { description, handler: open });
  pi.registerCommand("rex-model", {
    description,
    handler: async (_args, ctx) => open(ctx),
  });
}
