import { resolve } from "node:path";
import {
  getMarkdownTheme,
  keyHint,
  truncateToVisualLines,
  type Theme,
  type ThemeColor,
  type ToolDefinition,
} from "@earendil-works/pi-coding-agent";
import { Container, Marked, Markdown, Spacer, Text, truncateToWidth, visibleWidth, wrapTextWithAnsi, type Component } from "@earendil-works/pi-tui";
import { render as renderMermaid } from "lovely-mermaid";
import { ARGS_TRUNCATED_SUFFIX } from "../../domain/bounds.ts";
import type {
  Details,
  LegacyActivity,
  SubagentParams,
  ThinkingEntry,
  TimelineEntry,
  ToolCallEntry,
} from "../../domain/types.ts";
import {
  boldTitle,
  display,
  formatBadge,
  duration,
  durationColor,
  formatCost,
  formatTokens,
  formatTokenUsage,
  formatToolCall,
  shortenPath,
  shortenSessionPath,
  shortSessionId,
  highlightJsLines,
  linkPath,
  parseJsonObject,
  statusIconAndColor,
  styleInlineBackticks,
  THINKING_COLOR,
} from "./format.ts";
import { formatRoleName } from "./role-icons.ts";
import { shimmerLine, shimmerText } from "./shimmer.ts";

const MAX_COLLAPSED_TOP_LEVEL = 8;
const MAX_COLLAPSED_NESTED_RUNNING = 4;

interface HeaderMetadata {
  badges?: string[];
  shortId?: string;
  turnNumber?: number;
  model?: string;
  thinking?: { text: string; color: ThemeColor };
  cwd?: string;
}

interface CallRenderState {
  task?: string;
  taskMarkdown?: Markdown;
  headerTitle?: string;
  headerInvalid?: boolean;
  headerText?: Text;
  headerRendered?: boolean;
  headerRenderedMeta?: HeaderMetadata;
  headerMeta?: HeaderMetadata;
}

interface TimelineTree {
  topLevel: TimelineEntry[];
  childrenByParent: Map<string, ToolCallEntry[]>;
  orphanChildren: ToolCallEntry[];
}

function preview(text: string, limit: number, hint: (hidden: number) => string): Component {
  let cachedWidth: number | undefined;
  let cachedLines: readonly string[] | undefined;
  return {
    render(width) {
      if (cachedLines !== undefined && cachedWidth === width) return cachedLines;
      const { visualLines, skippedCount } = truncateToVisualLines(text, limit, width, 0, "start");
      const lines: readonly string[] = skippedCount
        ? [...visualLines, truncateToWidth(hint(skippedCount), width, "…")]
        : visualLines;
      cachedLines = lines;
      cachedWidth = width;
      return lines;
    },
    invalidate() {
      cachedWidth = undefined;
      cachedLines = undefined;
    },
  };
}

/** Prefix wrapped visual lines with a closed rounded vertical gutter (╭─ / │  / ╰─; single line ╰─). */
function gutterBlock(
  lines: string[],
  indent: string,
  color: ThemeColor,
  theme: Theme,
  gap = " ",
): Component {
  const first = `${indent}${theme.fg(color, "╭─")}${gap}`;
  const mid = `${indent}${theme.fg(color, "│ ")}${gap}`;
  const last = `${indent}${theme.fg(color, "╰─")}${gap}`;
  const prefixWidth = visibleWidth(first);
  let cachedWidth: number | undefined;
  let cachedLines: readonly string[] | undefined;
  return {
    render(width) {
      if (cachedLines !== undefined && cachedWidth === width) return cachedLines;
      const contentWidth = Math.max(1, width - prefixWidth);
      const visual: string[] = [];
      for (const line of lines) {
        visual.push(...(line ? wrapTextWithAnsi(line, contentWidth) : [""]));
      }
      const next: readonly string[] = visual.length === 0
        ? []
        : visual.length === 1
          ? [`${last}${visual[0]}`]
          : visual.map((line, i) => `${i === 0 ? first : i === visual.length - 1 ? last : mid}${line}`);
      cachedLines = next;
      cachedWidth = width;
      return next;
    },
    invalidate() {
      cachedWidth = undefined;
      cachedLines = undefined;
    },
  };
}

function reuseContainer(lastComponent: Component | undefined): Container {
  if (lastComponent instanceof Container) {
    lastComponent.clear();
    return lastComponent;
  }
  return new Container();
}

const markdownParser = new Marked();

function renderMermaidBlocks(markdown: string): string {
  return markdownParser.lexer(markdown).map((token) => {
    if (token.type !== "code" || token.lang?.trim().split(/\s+/, 1)[0]?.toLowerCase() !== "mermaid") {
      return token.raw;
    }
    const art = renderMermaid(token.text);
    if (!art || art.warnings.length > 0) return token.raw;
    return `${art.plain.map((line) => `\`${line || " "}\`  `).join("\n")}\n`;
  }).join("");
}

function resolveMarkdownTheme(): ReturnType<typeof getMarkdownTheme> | undefined {
  try {
    const mt = getMarkdownTheme();
    // Probe lazy global theme proxy so uninitialized environments fall back to plain Text.
    mt.heading("");
    return mt;
  } catch {
    return undefined;
  }
}

function fromLegacyActivity(item: LegacyActivity): TimelineEntry {
  if (item.kind === "thinking") {
    return {
      kind: "thinking",
      id: item.id,
      text: item.args,
      ...(item.thinkingTruncated ? { truncated: true } : {}),
      status: item.status,
      startedAt: item.startedAt,
      ...(item.durationMs !== undefined ? { durationMs: item.durationMs } : {}),
    };
  }
  return {
    kind: "tool",
    id: item.id,
    ...(item.parentId ? { parentId: item.parentId } : {}),
    name: item.name,
    argsJson: item.args,
    ...(item.argsTruncated ? { argsTruncated: true } : {}),
    ...(item.codeLines !== undefined ? { codeLines: item.codeLines } : {}),
    ...(item.error ? { errorSummary: item.error } : {}),
    status: item.status,
    startedAt: item.startedAt,
    ...(item.durationMs !== undefined ? { durationMs: item.durationMs } : {}),
  };
}

function normalizeEntries(details: Details | undefined): TimelineEntry[] {
  if (!details) return [];
  if (Array.isArray(details.entries)) return details.entries;
  if (Array.isArray(details.calls)) return details.calls.map(fromLegacyActivity);
  return [];
}

function buildTimelineTree(entries: TimelineEntry[]): TimelineTree {
  const entryIds = new Set(entries.map((entry) => entry.id));
  const childrenByParent = new Map<string, ToolCallEntry[]>();
  const orphanChildren: ToolCallEntry[] = [];
  const topLevel: TimelineEntry[] = [];

  for (const entry of entries) {
    if (entry.kind === "tool" && entry.parentId) {
      if (!entry.parentEvicted && entryIds.has(entry.parentId)) {
        const list = childrenByParent.get(entry.parentId) ?? [];
        list.push(entry);
        childrenByParent.set(entry.parentId, list);
      } else {
        orphanChildren.push(entry);
      }
    } else {
      topLevel.push(entry);
    }
  }
  return { topLevel, childrenByParent, orphanChildren };
}

function selectVisibleTopLevel(topLevel: TimelineEntry[], expanded: boolean): TimelineEntry[] {
  if (expanded) return topLevel;
  const running = topLevel.filter((entry) => entry.status === "running");
  const completedSlots = Math.max(0, MAX_COLLAPSED_TOP_LEVEL - running.length);
  const selected = new Set([
    ...running.slice(0, MAX_COLLAPSED_TOP_LEVEL),
    ...(completedSlots ? topLevel.filter((entry) => entry.status !== "running").slice(-completedSlots) : []),
  ]);
  return topLevel.filter((entry) => selected.has(entry));
}

function renderThinkingEntry(
  component: Container,
  entry: ThinkingEntry,
  expanded: boolean,
  theme: Theme,
): void {
  const { icon, color } = statusIconAndColor(entry.status);
  const label = entry.status === "running"
    ? "Thinking…"
    : entry.status === "ok"
      ? "Thought"
      : "Thinking interrupted";
  const tokPart = entry.tokens !== undefined && Number.isFinite(entry.tokens) && entry.tokens > 0
    ? ` ${theme.fg("muted", `(${formatTokens(entry.tokens)} tok)`)}`
    : "";
  const durPart = entry.durationMs === undefined
    ? ""
    : ` ${theme.fg(durationColor(entry.durationMs, "thinking"), duration(entry.durationMs))}`;
  if (entry.status === "running") {
    component.addChild(
      shimmerLine((now) => `${theme.fg(color, icon)} ${shimmerText(label, theme, "toolTitle", now)}${tokPart}${durPart}`),
    );
  } else {
    component.addChild(new Text(`${theme.fg(color, icon)} ${theme.fg("toolTitle", label)}${tokPart}${durPart}`, 0, 0));
  }

  if (expanded && entry.text) {
    const trimmed = display(entry.text).trimEnd();
    if (trimmed) {
      const lines = trimmed.split("\n").map((line) => styleInlineBackticks(line, "thinkingText", theme));
      component.addChild(gutterBlock(lines, "  ", "dim", theme, "  "));
    }
  }
  if (expanded && entry.truncated) {
    component.addChild(new Text(theme.fg("muted", "  … [thinking shortened to 4 KiB; see child session]"), 0, 0));
  }
}

function renderErrorGutter(component: Container, errorSummary: string | undefined, indent: string, theme: Theme): void {
  if (!errorSummary) return;
  const lines = display(errorSummary)
    .split("\n")
    .filter((line) => line.trim().length > 0)
    .map((line) => theme.fg("error", line));
  if (lines.length > 0) {
    component.addChild(gutterBlock(lines, indent, "error", theme));
  }
}

function visibleNestedChildren(
  entry: ToolCallEntry,
  childrenByParent: Map<string, ToolCallEntry[]>,
  expanded: boolean,
): ToolCallEntry[] {
  const nested = childrenByParent.get(entry.id);
  if (!nested || nested.length === 0) return [];
  if (expanded) return nested;
  return entry.status === "running"
    ? nested.filter((child) => child.status === "running").slice(0, MAX_COLLAPSED_NESTED_RUNNING)
    : [];
}

function countVisibleRunningTool(
  entry: ToolCallEntry,
  childrenByParent: Map<string, ToolCallEntry[]>,
  expanded: boolean,
  visited = new Set<string>(),
): number {
  if (visited.has(entry.id)) return 0;
  visited.add(entry.id);
  let count = entry.status === "running" ? 1 : 0;
  for (const child of visibleNestedChildren(entry, childrenByParent, expanded)) {
    count += countVisibleRunningTool(child, childrenByParent, expanded, visited);
  }
  return count;
}

function renderToolEntry(
  component: Container,
  entry: ToolCallEntry,
  childrenByParent: Map<string, ToolCallEntry[]>,
  expanded: boolean,
  theme: Theme,
  cwd: string | undefined,
  indent = "",
  visited = new Set<string>(),
  parentName?: string,
): void {
  if (visited.has(entry.id)) return;
  visited.add(entry.id);

  const nested = childrenByParent.get(entry.id);
  const { icon, color } = statusIconAndColor(entry.status);
  const durPart = entry.durationMs === undefined
    ? ""
    : theme.fg(durationColor(entry.durationMs, "tool"), ` ${duration(entry.durationMs)}`);
  const summary = `${indent}${theme.fg(color, icon)} ${formatToolCall(entry, theme, expanded, cwd, nested, true, !expanded && parentName !== "codemode")}`;
  if (parentName === "codemode") {
    const durationWidth = visibleWidth(durPart);
    component.addChild({
      render(width) {
        const budget = width - durationWidth;
        const line = budget > 3
          ? `${truncateToWidth(summary, budget, "...")}${durPart}`
          : truncateToWidth(`${summary}${durPart}`, width, "...");
        // The truncator emits a full SGR reset. Keep the surrounding tool box's background active.
        return [line.replaceAll("\x1b[0m", "\x1b[22;39m")];
      },
      invalidate() {},
    });
  } else {
    component.addChild(new Text(`${summary}${durPart}`, 0, 0));
  }

  if (expanded) renderErrorGutter(component, entry.errorSummary, `${indent}  `, theme);

  for (const child of visibleNestedChildren(entry, childrenByParent, expanded)) {
    renderToolEntry(component, child, childrenByParent, expanded, theme, cwd, `${indent}  `, visited, entry.name);
  }

  if (expanded && entry.name === "codemode") {
    const parsed = parseJsonObject(entry.argsJson);
    const rawCode = parsed && typeof parsed.code === "string" ? parsed.code : "";
    const strippedSuffix = rawCode.endsWith(ARGS_TRUNCATED_SUFFIX);
    const codeBody = strippedSuffix ? rawCode.slice(0, -ARGS_TRUNCATED_SUFFIX.length) : rawCode;
    if (codeBody.trim()) {
      component.addChild(gutterBlock(highlightJsLines(codeBody, theme), `${indent}  `, "dim", theme));
    }
    if (entry.argsTruncated || strippedSuffix) {
      component.addChild(new Text(theme.fg("muted", `${indent}  … [script shortened; see child session]`), 0, 0));
    }
  }
}

function renderTimeline(
  component: Container,
  entries: TimelineEntry[],
  details: Details | undefined,
  options: { expanded: boolean; isPartial: boolean },
  theme: Theme,
  cwd: string | undefined,
): void {
  const { topLevel, childrenByParent, orphanChildren } = buildTimelineTree(entries);
  const shown = selectVisibleTopLevel(topLevel, options.expanded);
  const visibleOrphans = options.expanded
    ? orphanChildren
    : orphanChildren.filter((child) => child.status === "running").slice(0, MAX_COLLAPSED_NESTED_RUNNING);

  if (entries.length || (options.isPartial && details)) component.addChild(new Spacer(1));

  const hidden = (details?.omitted ?? 0) + (topLevel.length - shown.length) + (orphanChildren.length - visibleOrphans.length);
  if (hidden > 0) {
    const suffix = details?.omitted
      ? "; full records in child session"
      : `, ${keyHint("app.tools.expand", "to expand")}`;
    component.addChild(new Text(theme.fg("muted", `… (${hidden} hidden activities${suffix})`), 0, 0));
  }

  let shownRunningCount = 0;
  const counted = new Set<string>();
  for (const orphan of visibleOrphans) {
    shownRunningCount += countVisibleRunningTool(orphan, childrenByParent, options.expanded, counted);
  }
  for (const entry of shown) {
    if (entry.kind === "tool") {
      shownRunningCount += countVisibleRunningTool(entry, childrenByParent, options.expanded, counted);
    }
  }
  const hiddenRunning = (details?.running ?? 0) - shownRunningCount;
  if (hiddenRunning > 0) {
    component.addChild(new Text(theme.fg("muted", `… (${hiddenRunning} more tools running)`), 0, 0));
  }

  const rendered = new Set<string>();
  for (const entry of shown) {
    if (entry.kind === "thinking") {
      renderThinkingEntry(component, entry, options.expanded, theme);
    } else {
      renderToolEntry(component, entry, childrenByParent, options.expanded, theme, cwd, "", rendered);
    }
  }

  if (visibleOrphans.length > 0) {
    component.addChild(new Text(theme.fg("muted", "… (nested calls from earlier evicted parent)"), 0, 0));
    for (const orphan of visibleOrphans) {
      renderToolEntry(component, orphan, childrenByParent, options.expanded, theme, cwd, "  ", rendered);
    }
  }

  const activeThinkingShown = shown.some((entry) => entry.kind === "thinking" && entry.status === "running");
  if (options.isPartial && details && !(details.activity === "Thinking" && activeThinkingShown)) {
    if (details.activity === "Thinking") {
      component.addChild(
        shimmerLine((now) => `${theme.fg("muted", "… ")}${shimmerText("Thinking…", theme, "muted", now)}`),
      );
    } else {
      component.addChild(new Text(theme.fg("muted", `… ${details.activity}`), 0, 0));
    }
  }
}

function removeChildSessionDiagnostic(
  output: string,
  sessionFile: string | undefined,
  sessionId: string | undefined,
): string {
  let cleaned = output;
  if (sessionId) {
    const escapedId = sessionId.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    cleaned = cleaned.replace(new RegExp(`\\n?\\[subagent_session: ${escapedId}\\]\\s*$`), "");
  }
  if (sessionFile) {
    const escaped = sessionFile.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    cleaned = cleaned.replace(new RegExp(`\\n?Child session: ${escaped}\\s*$`), "");
  }
  return cleaned;
}

function renderOutput(
  component: Container,
  output: string,
  expanded: boolean,
  isError: boolean,
  theme: Theme,
): void {
  if (!output) return;
  component.addChild(new Spacer(1));
  if (expanded && !isError) {
    const markdownTheme = resolveMarkdownTheme();
    if (markdownTheme) {
      component.addChild(new Markdown(output, 0, 0, markdownTheme, undefined, {
        transform: renderMermaidBlocks,
      }));
    } else {
      component.addChild(new Text(theme.fg("toolOutput", output), 0, 0));
    }
    return;
  }
  const styled = theme.fg(isError ? "error" : "toolOutput", output);
  if (expanded) {
    component.addChild(new Text(styled, 0, 0));
  } else {
    component.addChild(
      preview(styled, 5, (hidden) =>
        theme.fg("muted", `… (${hidden} more lines, ${keyHint("app.tools.expand", "to expand")})`),
      ),
    );
  }
}

function resolveUiBadge(details: Details, args: Partial<SubagentParams> | undefined): string | undefined {
  if (details.uiBadge) return details.uiBadge;
  // Backwards compatibility for legacy persisted Details created before writeBoundary/uiBadge existed.
  if (details.writeBoundary === undefined && args?.readOnly === true) return "Read-only";
  return undefined;
}

function resolveThinkingBadge(details: Details): { text: string; color: ThemeColor } | undefined {
  if (!details.effectiveThinking) return undefined;
  const changed = details.requestedThinking && details.requestedThinking !== details.effectiveThinking;
  return {
    text: `${changed ? `${details.requestedThinking} → ` : ""}${details.effectiveThinking}`,
    color: THINKING_COLOR[details.effectiveThinking] ?? "muted",
  };
}

function resolveUiBadges(details: Details, args: Partial<SubagentParams> | undefined): string[] {
  const badges: string[] = [];
  if (details.resumed) badges.push("Resumed");
  const primary = resolveUiBadge(details, args);
  if (primary) badges.push(primary);
  return badges;
}

function formatDisplayCwd(effectiveCwd: string | undefined, parentCwd: string | undefined): string | undefined {
  if (!effectiveCwd) return undefined;
  if (parentCwd && effectiveCwd === parentCwd) return undefined;
  return shortenPath(effectiveCwd, parentCwd);
}

function resolveHeaderMetadataFromDetails(
  details: Details,
  args: Partial<SubagentParams> | undefined,
): HeaderMetadata {
  const badges = resolveUiBadges(details, args);
  const rawId = details.sessionId ?? (typeof args?.resume === "string" ? args.resume.trim() : undefined);
  const shortId = rawId ? shortSessionId(rawId) : undefined;
  const turnNumber = details.resumed && details.turnNumber && details.turnNumber > 1 ? details.turnNumber : undefined;
  const model = details.effectiveModel;
  const thinking = resolveThinkingBadge(details);
  const cwd = formatDisplayCwd(details.effectiveCwd, details.parentCwd);
  return {
    ...(badges.length > 0 ? { badges } : {}),
    ...(shortId ? { shortId } : {}),
    ...(turnNumber !== undefined ? { turnNumber } : {}),
    ...(model ? { model } : {}),
    ...(thinking ? { thinking } : {}),
    ...(cwd ? { cwd } : {}),
  };
}

function resolveInitialBadgesFromArgs(
  title: string,
  args: Record<string, unknown> | undefined,
): string[] {
  if (title === "scout") return ["Read-only"];
  if (title === "oracle") {
    return args?.includeParentSession === undefined || args?.includeParentSession === false ? ["Blind"] : [];
  }
  if (title === "subagent") {
    const badges: string[] = [];
    if (typeof args?.resume === "string" && args.resume.trim()) badges.push("Resumed");
    if (args?.readOnly === true) badges.push("Read-only");
    return badges;
  }
  return [];
}

function formatResumedBadge(
  theme: Theme,
  turnNumber?: number,
  shortId?: string,
): string {
  const pieces = [formatBadge("Resumed", theme)];
  if (turnNumber !== undefined && turnNumber > 1) pieces.push(theme.fg("dim", `#${turnNumber}`));
  if (shortId) pieces.push(theme.fg("dim", shortId));
  return pieces.join(" ");
}

function formatHeaderLine(
  title: string,
  invalid: boolean,
  meta: HeaderMetadata | undefined,
  theme: Theme,
): string {
  const head = invalid
    ? `${boldTitle(theme, formatRoleName(title))} ${theme.fg("error", "[invalid arg]")}`
    : boldTitle(theme, formatRoleName(title));
  const parts = [head];
  let attachedIdToResumed = false;
  if (meta?.badges?.length) {
    for (const badge of meta.badges) {
      if (badge === "Resumed") {
        parts.push(formatResumedBadge(theme, meta.turnNumber, meta.shortId));
        attachedIdToResumed = true;
      } else {
        parts.push(formatBadge(badge, theme));
      }
    }
  }
  if (meta?.shortId && !attachedIdToResumed) {
    parts.push(theme.fg("dim", `#${meta.shortId}`));
  }
  if (meta?.model) parts.push(theme.fg("accent", display(meta.model)));
  if (meta?.thinking) parts.push(theme.fg(meta.thinking.color, meta.thinking.text));
  if (meta?.cwd) parts.push(theme.fg("dim", display(meta.cwd)));
  return parts.join(theme.fg("dim", " · "));
}

function syncCallHeader(
  details: Details,
  ctx: Parameters<NonNullable<ToolDefinition<any, Details>["renderResult"]>>[3],
  theme: Theme,
): { meta: HeaderMetadata; shownInHeader?: HeaderMetadata } {
  const meta = resolveHeaderMetadataFromDetails(details, ctx?.args as Partial<SubagentParams> | undefined);
  const state = ctx?.state as CallRenderState | undefined;
  if (!state?.headerText) return { meta };
  if (!state.headerRendered) {
    state.headerMeta = meta;
    state.headerText.setText(formatHeaderLine(state.headerTitle ?? "", Boolean(state.headerInvalid), meta, theme));
    return { meta, shownInHeader: meta };
  }
  return { meta, shownInHeader: state.headerRenderedMeta };
}

function renderFooter(
  component: Container,
  details: Details,
  entries: TimelineEntry[],
  options: { expanded: boolean; isPartial: boolean },
  ctx: Parameters<NonNullable<ToolDefinition<any, Details>["renderResult"]>>[3],
  theme: Theme,
  meta: HeaderMetadata,
  shownInHeader?: HeaderMetadata,
): void {
  component.addChild(new Spacer(1));
  const elapsed = options.isPartial ? Date.now() - details.startedAt : ctx?.durationMs ?? details.durationMs ?? 0;
  const parts = [theme.fg("dim", `${options.isPartial ? "Elapsed" : "Took"} ${duration(elapsed)}`)];

  if (details.toolCount) {
    parts.push(theme.fg("muted", `${details.toolCount} tool${details.toolCount === 1 ? "" : "s"}`));
  }
  const cost = details.usage?.cost?.total;
  if (cost !== undefined && cost > 0) parts.push(theme.fg("text", formatCost(cost)));

  const shownBadges = new Set(shownInHeader?.badges ?? []);
  let attachedIdToResumed = Boolean(shownInHeader?.shortId);
  if (meta.badges?.length) {
    for (const badge of meta.badges) {
      if (!shownBadges.has(badge)) {
        if (badge === "Resumed") {
          parts.push(formatResumedBadge(theme, meta.turnNumber, meta.shortId));
          attachedIdToResumed = true;
        } else {
          parts.push(formatBadge(badge, theme));
        }
      }
    }
  }
  if (meta.shortId && !attachedIdToResumed) {
    parts.push(theme.fg("dim", `#${meta.shortId}`));
  }
  if (details.resumed && (details.resumedFromStatus === "error" || details.resumedFromStatus === "cancelled")) {
    const origin = details.resumedFromStatus === "cancelled" ? "after cancel" : "after error";
    parts.push(theme.fg("dim", origin));
  }
  if (meta.model && !shownInHeader?.model) parts.push(theme.fg("accent", display(meta.model)));
  if (options.expanded && meta.thinking && !shownInHeader?.thinking) {
    parts.push(theme.fg(meta.thinking.color, meta.thinking.text));
  }
  if (options.expanded) {
    parts.push(...formatTokenUsage(details.usage, theme));
    if (details.cumulativeUsage) {
      const cumCost = details.cumulativeUsage.cost?.total;
      const cumSummary = cumCost !== undefined && cumCost > 0
        ? `session ${formatCost(cumCost)} · ${formatTokens(details.cumulativeUsage.totalTokens)} tok`
        : `session ${formatTokens(details.cumulativeUsage.totalTokens)} tok`;
      parts.push(theme.fg("dim", `(${cumSummary})`));
    }
  }

  if (details.sessionFile && (ctx?.isError || details.omitted || options.expanded)) {
    const linked = linkPath(
      theme.fg("dim", shortenSessionPath(details.sessionFile)),
      details.sessionFile,
      details.effectiveCwd ?? ctx?.cwd,
    );
    parts.push(`${theme.fg("dim", "Session: ")}${linked}`);
  }

  // Keep the session locator on the same footer row as the elapsed summary.
  component.addChild(new Text(parts.join(theme.fg("dim", " · ")), 0, 0));

  if (meta.cwd && details.parentCwd && details.effectiveCwd !== details.parentCwd && !shownInHeader?.cwd) {
    component.addChild(new Text(theme.fg("dim", `Cwd: ${display(meta.cwd)}`), 0, 0));
  }
}

export function createRenderCall(title: string) {
  return (
    args: (Partial<Pick<SubagentParams, "task" | "description" | "readOnly" | "cwd" | "resume">> & { includeParentSession?: unknown }) | undefined,
    theme: Theme,
    ctx: Parameters<NonNullable<ToolDefinition["renderCall"]>>[2],
  ) => {
    const component = reuseContainer(ctx?.lastComponent);
    const invalidDesc = args?.description !== undefined && typeof args.description !== "string";
    const invalidTask = args?.task !== undefined && typeof args.task !== "string";
    const invalidResume = args?.resume !== undefined && typeof args.resume !== "string";
    const invalid = invalidDesc || invalidTask || invalidResume;
    const state = ctx?.state as CallRenderState | undefined;
    const initialBadges = resolveInitialBadgesFromArgs(title, args as Record<string, unknown> | undefined);
    const initialResumeId = title === "subagent" && typeof args?.resume === "string" && args.resume.trim()
      ? shortSessionId(args.resume)
      : undefined;
    const requestedCwd = typeof (args as Record<string, unknown> | undefined)?.cwd === "string"
      ? (args as Record<string, unknown>).cwd as string
      : undefined;
    const resolvedCwd = requestedCwd ? resolve(ctx?.cwd ?? process.cwd(), requestedCwd) : undefined;
    const initialCwd = formatDisplayCwd(resolvedCwd, ctx?.cwd);
    const initialMeta: HeaderMetadata | undefined = state?.headerMeta ?? (
      initialBadges.length > 0 || initialResumeId || initialCwd
        ? {
            ...(initialBadges.length > 0 ? { badges: initialBadges } : {}),
            ...(initialResumeId ? { shortId: initialResumeId } : {}),
            ...(initialCwd ? { cwd: initialCwd } : {}),
          }
        : undefined
    );
    const headerText = new Text(formatHeaderLine(title, invalid, initialMeta, theme), 0, 0);
    if (state) {
      state.headerTitle = title;
      state.headerInvalid = invalid;
      state.headerText = headerText;
      state.headerRendered = false;
      state.headerRenderedMeta = undefined;
    }
    const headerComponent: Component = {
      render(width) {
        if (state) {
          state.headerRendered = true;
          state.headerRenderedMeta = state.headerMeta ?? initialMeta;
        }
        return headerText.render(width);
      },
      invalidate() {
        headerText.invalidate();
      },
    };
    component.addChild(headerComponent);
    const desc = typeof args?.description === "string" ? display(args.description).trim() : "";
    const task = typeof args?.task === "string" ? display(args.task).trim() : "";

    if (ctx?.expanded) {
      if (desc) component.addChild(new Text(theme.fg("toolTitle", desc), 0, 0));
      if (desc && task) component.addChild(new Spacer(1));
      if (task) {
        const markdownTheme = resolveMarkdownTheme();
        if (markdownTheme) {
          if (state && state.task === task && state.taskMarkdown) {
            component.addChild(state.taskMarkdown);
          } else {
            const md = new Markdown(task, 0, 0, markdownTheme, undefined, {
              transform: renderMermaidBlocks,
            });
            if (state) {
              state.task = task;
              state.taskMarkdown = md;
            }
            component.addChild(md);
          }
        } else {
          component.addChild(new Text(task, 0, 0));
        }
      }
      return component;
    }

    const request = [desc, task].filter(Boolean).join("\n\n");
    if (request) {
      const hint = (hidden: number) =>
        theme.fg("muted", `… (${hidden} more lines, ${keyHint("app.tools.expand", "to expand")})`);
      component.addChild(preview(request, 10, hint));
    }
    return component;
  };
}

export const renderCall = createRenderCall("subagent");

export const renderResult: NonNullable<ToolDefinition<any, Details>["renderResult"]> = (
  result,
  options,
  theme,
  ctx,
) => {
  const component = reuseContainer(ctx?.lastComponent);
  const details = result.details;
  const entries = normalizeEntries(details);
  const cwd = details?.effectiveCwd ?? ctx?.cwd;

  renderTimeline(component, entries, details, options, theme, cwd);

  if (!options.isPartial) {
    const output = removeChildSessionDiagnostic(display(
      result.content
        .filter((part) => part.type === "text")
        .map((part) => part.text)
        .join("\n"),
    ), details?.sessionFile, details?.sessionId);
    renderOutput(component, output, options.expanded, Boolean(ctx?.isError), theme);
  }

  if (details) {
    const { meta, shownInHeader } = syncCallHeader(details, ctx, theme);
    renderFooter(component, details, entries, options, ctx, theme, meta, shownInHeader);
  }
  return component;
};
