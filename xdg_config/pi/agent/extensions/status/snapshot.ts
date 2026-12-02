import type {
  ExtensionAPI,
  ExtensionContext,
  SessionEntry,
  Theme,
} from "@earendil-works/pi-coding-agent";

export interface UsageSummary {
  input: number;
  output: number;
  cacheHit?: number;
  cost: number;
  usageAvailable: boolean;
  costAvailable: boolean;
}

export interface StatusSnapshot extends UsageSummary {
  provider?: string;
  model?: string;
  sessionName?: string;
  thinking?: Parameters<Theme["getThinkingBorderColor"]>[0];
  subscription: boolean;
  contextPercent?: number;
  contextWindow: number;
  autoCompact: boolean;
}

export interface SnapshotStore {
  refresh(pi: ExtensionAPI, ctx: ExtensionContext): StatusSnapshot;
  resolve(pi: ExtensionAPI, ctx: ExtensionContext): StatusSnapshot;
  peek(): StatusSnapshot | undefined;
  clear(): void;
}

export function summarizeUsage(entries: readonly SessionEntry[]): UsageSummary {
  let input = 0;
  let output = 0;
  let cost = 0;
  let cacheHit: number | undefined;
  let usageAvailable = false;
  let costAvailable = false;

  for (const entry of entries) {
    // Non-message work (for example cache warming) is billed too, regardless of kind.
    const usage =
      entry.type === "usage"
        ? entry.usage
        : entry.type === "message" && entry.message.role === "assistant"
          ? entry.message.usage
          : entry.type === "message" && entry.message.role === "toolResult"
            ? entry.message.usage
            : (entry.type === "branch_summary" || entry.type === "compaction") && entry.usage
              ? entry.usage
              : undefined;
    if (!usage) continue;
    usageAvailable = true;
    input += Number.isFinite(usage.input) ? usage.input : 0;
    output += Number.isFinite(usage.output) ? usage.output : 0;
    if (Number.isFinite(usage.cost?.total)) {
      cost += usage.cost.total;
      costAvailable = true;
    }
    // Cache hit describes the latest assistant prompt, not background work or totals.
    if (entry.type === "message" && entry.message.role === "assistant") {
      const promptInput = Number.isFinite(usage.input) ? Math.max(0, usage.input) : 0;
      const cacheRead = Number.isFinite(usage.cacheRead) ? Math.max(0, usage.cacheRead) : 0;
      const cacheWrite = Number.isFinite(usage.cacheWrite) ? Math.max(0, usage.cacheWrite) : 0;
      const prompt = promptInput + cacheRead + cacheWrite;
      cacheHit = prompt > 0 ? (cacheRead / prompt) * 100 : undefined;
    }
  }

  return { input, output, cacheHit, cost, usageAvailable, costAvailable };
}

export function isUsingSubscription(ctx: ExtensionContext): boolean {
  if (!ctx.model) return false;
  // Kimi Coding is subscription-backed despite using API-key authentication.
  if (ctx.model.provider === "kimi-coding") return true;
  return ctx.modelRegistry.isUsingOAuth(ctx.model)
    && ctx.modelRegistry.getProvider(ctx.model.provider)?.auth.oauth?.isSubscription === true;
}

export function readAutoCompact(pi: ExtensionAPI, fallback = true): boolean {
  try {
    return pi.getSettings().compaction?.enabled ?? true;
  } catch {
    return fallback;
  }
}

export function createSnapshotStore(): SnapshotStore {
  let current: StatusSnapshot | undefined;

  const refresh = (pi: ExtensionAPI, ctx: ExtensionContext): StatusSnapshot => {
    const usage = summarizeUsage(ctx.sessionManager.getEntries());
    const context = ctx.getContextUsage();
    current = {
      provider: ctx.model?.provider,
      model: ctx.model?.id,
      sessionName: pi.getSessionName(),
      thinking: pi.getThinkingLevel(),
      ...usage,
      subscription: isUsingSubscription(ctx),
      contextPercent: context?.percent ?? undefined,
      contextWindow: context?.contextWindow ?? ctx.model?.contextWindow ?? 0,
      autoCompact: readAutoCompact(pi, current?.autoCompact ?? true),
    };
    return current;
  };

  const resolve = (pi: ExtensionAPI, ctx: ExtensionContext): StatusSnapshot => {
    if (!current) return refresh(pi, ctx);
    const autoCompact = readAutoCompact(pi, current.autoCompact);
    if (current.autoCompact !== autoCompact) {
      current = { ...current, autoCompact };
    }
    return current;
  };

  const peek = () => current;

  const clear = () => {
    current = undefined;
  };

  return { refresh, resolve, peek, clear };
}
