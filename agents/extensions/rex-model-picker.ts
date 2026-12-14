import {
  getSelectListTheme,
  type ExtensionAPI,
  type ExtensionContext,
  type KeybindingsManager,
  type Theme,
} from "@earendil-works/pi-coding-agent";
import {
  Input,
  SelectList,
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
const MODEL_PICKER_MAX_HEIGHT_RATIO = 0.504; // 10% below the current 56% cap.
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

function modelDescription(choice: ModelChoice, compact: boolean): string {
  const model = choice.model;
  const abilities = [
    model.reasoning ? THINKING_ICON : " ",
    model.input.includes("image") ? IMAGE_ICON : " ",
  ].join(" ");
  const context = `${formatTokens(model.contextWindow)} ctx`;
  const output = `${formatTokens(model.maxTokens)} out`;
  const price = `${formatPrice(model.cost.input)}/${formatPrice(model.cost.output)}`;
  if (compact) return `${providerIcon(model.provider)} ${formatTokens(model.contextWindow)}/${formatTokens(model.maxTokens)} ${abilities}`;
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
  // Keep the picker keyed by the model reference, not by registry entry.
  // Providers can contribute the same model more than once while refreshing.
  const availableByKey = new Map<string, Model>(
    available.map((model) => [`${model.provider}\0${model.id}`, model] as const),
  );
  const availableModels = [...availableByKey.values()];
  const settings = pi.getSettings();
  const scoped = ctx.scopedModels.length > 0;
  const scopedCandidates = scoped
    ? [
        ...new Map(
          ctx.scopedModels.flatMap(({ model, thinkingLevel }) => {
            const key = `${model.provider}\0${model.id}`;
            const refreshed = availableByKey.get(key);
            return refreshed ? [[key, { model: refreshed, thinkingLevel }] as const] : [];
          }),
        ).values(),
      ]
    : [];
  const candidates =
    scopedCandidates.length > 0
      ? scopedCandidates
      : availableModels.map((model) => ({ model, thinkingLevel: undefined }));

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

function frame(lines: string[], innerWidth: number, color: (text: string) => string): string[] {
  return [
    color(`╭${"─".repeat(innerWidth)}╮`),
    ...lines.map((line) => {
      const rendered = truncateToWidth(line, innerWidth, "");
      const padding = " ".repeat(Math.max(0, innerWidth - visibleWidth(rendered)));
      return `${color("│")}${rendered}${padding}${color("│")}`;
    }),
    color(`╰${"─".repeat(innerWidth)}╯`),
  ];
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
  private list: SelectList;
  private readonly input: Input;
  private filter = "";
  private matches: ModelChoice[] = [];
  private layoutKey = "";

  constructor(
    private readonly tui: TUI,
    private readonly theme: Theme,
    private readonly keybindings: KeybindingsManager,
    private readonly choices: ModelChoice[],
    private readonly done: (value: string | undefined) => void,
  ) {
    this.input = new Input({ prompt: "Model: " });
    this.input.focused = true;
    this.list = new SelectList([], 1, getSelectListTheme());
    this.updateMatches();
  }

  private updateMatches(): void {
    const query = this.filter.toLowerCase();
    this.matches = this.choices.filter((choice) =>
      modelSearchText(choice).includes(query),
    );
    this.list.setSelectedIndex(0);
    this.layoutKey = "";
  }

  private layout(listHeight: number, compact: boolean): void {
    const visible = Math.max(1, Math.min(MAX_VISIBLE_ITEMS, listHeight));
    const key = `${listHeight}:${compact}`;
    if (this.layoutKey === key) return;
    const selected = this.layoutKey ? this.list.getSelectedItem()?.value : undefined;
    this.layoutKey = key;
    const items: SelectItem[] = this.matches.map((choice) => ({
      value: modelRef(choice),
      label: `${marker(choice)}${modelName(choice)}`,
      description: modelDescription(choice, compact),
    }));
    const theme = getSelectListTheme();
    this.list = new SelectList(items, visible, {
      ...theme,
      scrollInfo: () => "",
    }, MODEL_LIST_LAYOUT);
    if (selected) this.list.setSelectedIndex(items.findIndex((item) => item.value === selected));
    this.list.onSelect = (item) => this.done(item.value);
    this.list.onCancel = () => this.done(undefined);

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
      this.updateMatches();
    }
    this.tui.requestRender();
  }

  render(width: number): string[] {
    const rows = this.tui.terminal.rows;
    const height = Math.min(rows, Math.max(7, Math.min(Math.floor(rows * MODEL_PICKER_MAX_HEIGHT_RATIO), rows - 4)));
    const framed = height >= 4 && width >= 3;
    const innerWidth = framed ? width - 2 : width;
    const color = (value: string) => this.theme.fg("border", value);
    const search = height >= 11 && innerWidth >= 15
      ? new RoundedInput(this.input, color, this.matches.length).render(innerWidth)
      : this.input.render(innerWidth);
    const gap = height >= 11 ? [""] : [];
    const listHeight = Math.max(
      1,
      height - (framed ? 2 : 0) - search.length - 2 * gap.length,
    );
    this.layout(listHeight, width < 72);
    const renderedList = this.list.render(innerWidth).slice(0, listHeight);
    const list = [
      ...renderedList,
      ...Array.from({ length: Math.max(0, listHeight - renderedList.length) }, () => ""),
    ];
    const lines = [...search, ...gap, ...list, ...gap];
    return framed ? frame(lines, innerWidth, color) : lines;
  }

  invalidate(): void {
    this.input.invalidate();
    this.list.invalidate();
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
        margin: { left: 2, right: 2 },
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
