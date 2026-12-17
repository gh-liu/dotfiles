const DURATION_TAG_PREFIX = "[tool duration: ";
const DURATION_TAG_SUFFIX = "]";
const MAX_NESTED_CALL_GROUPS = 6;
const SLOW_NESTED_MAX_MS = 1_000;

export interface AnnotateToolDurationsOptions {
  /** Minimum duration in milliseconds before injecting a timing tag. Defaults to 0 (all recorded durations). */
  minDurationMs?: number;
}

interface ContentBlockLike {
  readonly type: string;
  readonly text?: string;
}

interface TimelineMessage {
  readonly role: string;
  readonly timestamp?: unknown;
  readonly durationMs?: unknown;
  readonly content?: unknown;
}

interface ToolResultLike extends TimelineMessage {
  readonly role: "toolResult";
  readonly content?: readonly ContentBlockLike[];
  readonly details?: unknown;
  readonly nestedCalls?: { readonly calls?: unknown };
}

interface TimedNestedCall {
  name: string;
  durationMs: number;
}

interface NestedCallGroup {
  name: string;
  count: number;
  totalMs: number;
  maxMs: number;
}

function isValidDuration(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value) && value >= 0;
}

/**
 * Format a non-negative duration in milliseconds into a compact human-readable string.
 * Handles rounding rollovers cleanly (e.g., 999.6ms -> "1.0s", 59.96s -> "1m 0s").
 */
export function formatDurationMs(durationMs: number): string {
  if (!isValidDuration(durationMs)) {
    throw new RangeError(`Expected a finite non-negative duration in ms, received ${String(durationMs)}`);
  }

  const roundedMs = Math.round(durationMs);
  if (roundedMs < 1000) {
    return `${roundedMs}ms`;
  }

  const tenthsOfSecond = Math.round(durationMs / 100);
  if (tenthsOfSecond < 600) {
    return `${(tenthsOfSecond / 10).toFixed(1)}s`;
  }

  const totalSeconds = Math.round(durationMs / 1000);
  if (totalSeconds < 3600) {
    const minutes = Math.floor(totalSeconds / 60);
    const seconds = totalSeconds % 60;
    return `${minutes}m ${seconds}s`;
  }

  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;
  return `${hours}h ${minutes}m ${seconds}s`;
}

function collectTimedCalls(candidate: unknown): TimedNestedCall[] {
  if (!Array.isArray(candidate)) return [];
  const calls: TimedNestedCall[] = [];
  for (const entry of candidate) {
    if (typeof entry !== "object" || entry === null) continue;
    const record = entry as { name?: unknown; durationMs?: unknown };
    if (typeof record.name === "string" && record.name.length > 0 && isValidDuration(record.durationMs)) {
      calls.push({ name: record.name, durationMs: record.durationMs });
    }
  }
  return calls;
}

function extractNestedCalls(message: ToolResultLike): TimedNestedCall[] {
  // Prefer `details.calls` when present (e.g., codemode includes both `tools.*` and `models.*` calls).
  if (typeof message.details === "object" && message.details !== null && "calls" in message.details) {
    const fromDetails = collectTimedCalls((message.details as { calls?: unknown }).calls);
    if (fromDetails.length > 0) return fromDetails;
  }
  return collectTimedCalls(message.nestedCalls?.calls);
}

function summarizeNestedCalls(calls: readonly TimedNestedCall[]): string | undefined {
  if (calls.length === 0) return undefined;

  const grouped = new Map<string, NestedCallGroup>();
  for (const call of calls) {
    const existing = grouped.get(call.name);
    if (existing) {
      existing.count += 1;
      existing.totalMs += call.durationMs;
      if (call.durationMs > existing.maxMs) existing.maxMs = call.durationMs;
    } else {
      grouped.set(call.name, {
        name: call.name,
        count: 1,
        totalMs: call.durationMs,
        maxMs: call.durationMs,
      });
    }
  }

  const sorted = [...grouped.values()].sort((a, b) => {
    if (b.totalMs !== a.totalMs) return b.totalMs - a.totalMs;
    return a.name < b.name ? -1 : a.name > b.name ? 1 : 0;
  });

  const visible = sorted.slice(0, MAX_NESTED_CALL_GROUPS).map((group) => {
    if (group.count === 1) {
      return `${group.name} ${formatDurationMs(group.totalMs)}`;
    }
    const base = `${group.name} x${group.count} ${formatDurationMs(group.totalMs)}`;
    return group.maxMs >= SLOW_NESTED_MAX_MS ? `${base} (max ${formatDurationMs(group.maxMs)})` : base;
  });

  const omitted = sorted.length - visible.length;
  if (omitted > 0) {
    visible.push(`+${omitted} more`);
  }

  return visible.join(", ");
}

export function formatDurationTag(durationMs: number, nestedSummary?: string): string {
  const outer = formatDurationMs(durationMs);
  return nestedSummary
    ? `${DURATION_TAG_PREFIX}${outer}; calls: ${nestedSummary}${DURATION_TAG_SUFFIX}`
    : `${DURATION_TAG_PREFIX}${outer}${DURATION_TAG_SUFFIX}`;
}

function hasVisibleText(message: TimelineMessage): boolean {
  return Array.isArray(message.content) && message.content.some(
    (block) => block?.type === "text" && typeof block.text === "string" && block.text.trim().length > 0,
  );
}

function isToolResultMessage(message: TimelineMessage): message is ToolResultLike {
  return message.role === "toolResult";
}

function hasDurationTag(content: readonly ContentBlockLike[]): boolean {
  const last = content.at(-1);
  return (
    last?.type === "text" &&
    typeof last.text === "string" &&
    last.text.startsWith(DURATION_TAG_PREFIX) &&
    last.text.endsWith(DURATION_TAG_SUFFIX)
  );
}

/**
 * Purely annotate toolResult messages that carry a recorded `durationMs` for LLM visibility.
 * Includes a compact nested-call duration breakdown for tools like `codemode`.
 *
 * Returns `undefined` when no message needs annotation so callers can leave context untouched.
 * Only use the transcript up to each result so appending messages preserves cached prefixes.
 */
export function annotateToolDurations<TMessage extends TimelineMessage>(
  messages: readonly TMessage[],
  options: AnnotateToolDurationsOptions = {},
): TMessage[] | undefined {
  const minDurationMs = options.minDurationMs ?? 0;
  let changed = false;
  let turnStart: number | undefined;
  let lastUpdate: number | "none" | "unknown" = "none";

  const next = messages.map((message) => {
    const { timestamp } = message;
    if (message.role === "user") {
      turnStart = isValidDuration(timestamp) ? timestamp : undefined;
      lastUpdate = "none";
    } else if (message.role === "assistant" && hasVisibleText(message)) {
      // Pi timestamps the start of the model request, before it generates the reply.
      lastUpdate = isValidDuration(timestamp) && isValidDuration(message.durationMs)
        ? timestamp + message.durationMs
        : "unknown";
    }
    if (!isToolResultMessage(message)) return message;

    const { durationMs } = message;
    if (!isValidDuration(durationMs) || durationMs < minDurationMs) {
      return message;
    }

    const content = Array.isArray(message.content) ? message.content : [];
    if (hasDurationTag(content)) {
      return message;
    }

    changed = true;
    const nestedSummary = summarizeNestedCalls(extractNestedCalls(message));
    let text = formatDurationTag(durationMs, nestedSummary);
    if (turnStart !== undefined && isValidDuration(timestamp) && timestamp >= turnStart) {
      let since: string = "unknown";
      if (typeof lastUpdate !== "number") {
        since = lastUpdate;
      } else if (lastUpdate >= turnStart && lastUpdate <= timestamp) {
        since = formatDurationMs(timestamp - lastUpdate);
      }
      text += `\n[turn elapsed: ${formatDurationMs(timestamp - turnStart)}; since last update: ${since}]`;
    }
    const tagBlock = { type: "text" as const, text };
    return {
      ...message,
      content: [...content, tagBlock],
    } as TMessage;
  });

  return changed ? next : undefined;
}
