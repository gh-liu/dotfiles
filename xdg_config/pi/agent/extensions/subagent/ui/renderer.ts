import {
  getMarkdownTheme,
  keyHint,
  truncateToVisualLines,
  type Theme,
  type ThemeColor,
  type ToolDefinition,
} from "@earendil-works/pi-coding-agent";
import { Container, Markdown, Spacer, Text, visibleWidth, wrapTextWithAnsi, type Component } from "@earendil-works/pi-tui";
import { ARGS_TRUNCATED_SUFFIX } from "../core/bounds.ts";
import type {
  Details,
  LegacyActivity,
  SubagentParams,
  ThinkingEntry,
  TimelineEntry,
  ToolCallEntry,
} from "../types.ts";
import {
  boldTitle,
  display,
  duration,
  durationColor,
  formatCost,
  formatTokenUsage,
  formatToolCall,
  highlightJsLines,
  parseJsonObject,
  statusIconAndColor,
  styleInlineBackticks,
  THINKING_COLOR,
} from "./format.ts";

const MAX_COLLAPSED_TOP_LEVEL = 8;
const MAX_COLLAPSED_NESTED_RUNNING = 4;

interface CallRenderState {
  task?: string;
  taskMarkdown?: Markdown;
}

interface TimelineTree {
  topLevel: TimelineEntry[];
  childrenByParent: Map<string, ToolCallEntry[]>;
  orphanChildren: ToolCallEntry[];
}

function preview(text: string, limit: number, hint: (hidden: number) => string): Component {
  return {
    render(width) {
      const { visualLines, skippedCount } = truncateToVisualLines(text, limit, width, 0, "start");
      return skippedCount ? [...visualLines, ...new Text(hint(skippedCount), 0, 0).render(width)] : visualLines;
    },
    invalidate() {},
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
  return {
    render(width) {
      const contentWidth = Math.max(1, width - prefixWidth);
      const visual: string[] = [];
      for (const line of lines) {
        visual.push(...(line ? wrapTextWithAnsi(line, contentWidth) : [""]));
      }
      if (visual.length === 0) return [];
      if (visual.length === 1) return [`${last}${visual[0]}`];
      return visual.map((line, i) => `${i === 0 ? first : i === visual.length - 1 ? last : mid}${line}`);
    },
    invalidate() {},
  };
}

function reuseContainer(lastComponent: Component | undefined): Container {
  if (lastComponent instanceof Container) {
    lastComponent.clear();
    return lastComponent;
  }
  return new Container();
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
  const durPart = entry.durationMs === undefined
    ? ""
    : `${theme.fg("dim", " · ")}${theme.fg(durationColor(entry.durationMs, "thinking"), duration(entry.durationMs))}`;
  component.addChild(new Text(`${theme.fg(color, icon)} ${theme.fg("toolTitle", label)}${durPart}`, 0, 0));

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

function renderToolEntry(
  component: Container,
  entry: ToolCallEntry,
  nested: ToolCallEntry[] | undefined,
  expanded: boolean,
  theme: Theme,
  cwd: string | undefined,
  indent = "",
): void {
  const { icon, color } = statusIconAndColor(entry.status);
  const durPart = entry.durationMs === undefined
    ? ""
    : theme.fg(durationColor(entry.durationMs, "tool"), ` ${duration(entry.durationMs)}`);
  component.addChild(
    new Text(`${indent}${theme.fg(color, icon)} ${formatToolCall(entry, theme, expanded, cwd, nested)}${durPart}`, 0, 0),
  );

  if (expanded) renderErrorGutter(component, entry.errorSummary, `${indent}  `, theme);

  if (nested && nested.length > 0) {
    const nestedToShow = expanded
      ? nested
      : entry.status === "running"
        ? nested.filter((child) => child.status === "running").slice(0, MAX_COLLAPSED_NESTED_RUNNING)
        : [];
    for (const child of nestedToShow) {
      renderToolEntry(component, child, undefined, expanded, theme, cwd, `${indent}  `);
    }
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

  let shownRunningCount = visibleOrphans.filter((child) => child.status === "running").length;
  for (const entry of shown) {
    if (entry.kind === "tool" && entry.status === "running") shownRunningCount++;
    const children = childrenByParent.get(entry.id);
    if (children) {
      const runningChildren = children.filter((child) => child.status === "running").length;
      shownRunningCount += options.expanded
        ? runningChildren
        : entry.status === "running"
          ? Math.min(runningChildren, MAX_COLLAPSED_NESTED_RUNNING)
          : 0;
    }
  }
  const hiddenRunning = (details?.running ?? 0) - shownRunningCount;
  if (hiddenRunning > 0) {
    component.addChild(new Text(theme.fg("muted", `… (${hiddenRunning} more tools running)`), 0, 0));
  }

  for (const entry of shown) {
    if (entry.kind === "thinking") {
      renderThinkingEntry(component, entry, options.expanded, theme);
    } else {
      renderToolEntry(component, entry, childrenByParent.get(entry.id), options.expanded, theme, cwd);
    }
  }

  if (visibleOrphans.length > 0) {
    component.addChild(new Text(theme.fg("muted", "… (nested calls from earlier evicted parent)"), 0, 0));
    for (const orphan of visibleOrphans) {
      renderToolEntry(component, orphan, undefined, options.expanded, theme, cwd, "  ");
    }
  }

  const activeThinkingShown = shown.some((entry) => entry.kind === "thinking" && entry.status === "running");
  if (options.isPartial && details && !(details.activity === "Thinking" && activeThinkingShown)) {
    component.addChild(new Text(theme.fg("muted", `… ${details.activity}`), 0, 0));
  }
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
      component.addChild(new Markdown(output, 0, 0, markdownTheme));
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

function renderFooter(
  component: Container,
  details: Details,
  options: { expanded: boolean; isPartial: boolean },
  ctx: Parameters<NonNullable<ToolDefinition<any, Details>["renderResult"]>>[3],
  theme: Theme,
): void {
  component.addChild(new Spacer(1));
  const elapsed = options.isPartial ? Date.now() - details.startedAt : ctx?.durationMs ?? details.durationMs ?? 0;
  const parts = [theme.fg("dim", `${options.isPartial ? "Elapsed" : "Took"} ${duration(elapsed)}`)];

  if (details.toolCount) {
    parts.push(theme.fg("muted", `${details.toolCount} tool${details.toolCount === 1 ? "" : "s"}`));
  }
  const cost = details.usage?.cost?.total;
  if (cost !== undefined && cost > 0) parts.push(theme.fg("text", formatCost(cost)));

  const badge = resolveUiBadge(details, ctx?.args as Partial<SubagentParams> | undefined);
  if (badge) parts.push(theme.fg("muted", display(badge)));

  if (details.effectiveModel && details.effectiveModel !== details.parentModel) {
    parts.push(theme.fg("accent", display(details.effectiveModel)));
  }
  if (options.expanded && details.effectiveThinking) {
    const changed = details.requestedThinking && details.requestedThinking !== details.effectiveThinking;
    const thinkingColor = THINKING_COLOR[details.effectiveThinking] ?? "muted";
    parts.push(
      theme.fg(
        thinkingColor,
        `Thinking ${changed ? `${details.requestedThinking} → ` : ""}${details.effectiveThinking}`,
      ),
    );
  }
  if (options.expanded) parts.push(...formatTokenUsage(details.usage, theme));

  component.addChild(new Text(parts.join(theme.fg("dim", " · ")), 0, 0));

  if (details.effectiveCwd && details.parentCwd && details.effectiveCwd !== details.parentCwd) {
    component.addChild(new Text(theme.fg("dim", `Cwd: ${display(details.effectiveCwd)}`), 0, 0));
  }
  if (details.sessionFile && (ctx?.isError || details.omitted)) {
    component.addChild(new Text(theme.fg("dim", `Child session: ${display(details.sessionFile)}`), 0, 0));
  }
}

export function createRenderCall(title: string) {
  return (
    args: Partial<Pick<SubagentParams, "task" | "description">> | undefined,
    theme: Theme,
    ctx: Parameters<NonNullable<ToolDefinition["renderCall"]>>[2],
  ) => {
    const component = reuseContainer(ctx?.lastComponent);
    component.addChild(new Text(boldTitle(theme, title), 0, 0));
    const desc = typeof args?.description === "string" ? display(args.description).trim() : "";
    const task = typeof args?.task === "string" ? display(args.task).trim() : "";

    if (ctx?.expanded) {
      if (desc) component.addChild(new Text(theme.fg("toolTitle", desc), 0, 0));
      if (desc && task) component.addChild(new Spacer(1));
      if (task) {
        const markdownTheme = resolveMarkdownTheme();
        if (markdownTheme) {
          const state = ctx.state as CallRenderState | undefined;
          if (state && state.task === task && state.taskMarkdown) {
            component.addChild(state.taskMarkdown);
          } else {
            const md = new Markdown(task, 0, 0, markdownTheme);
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
    const output = display(
      result.content
        .filter((part) => part.type === "text")
        .map((part) => part.text)
        .join("\n"),
    );
    renderOutput(component, output, options.expanded, Boolean(ctx?.isError), theme);
  }

  if (details) {
    renderFooter(component, details, options, ctx, theme);
  }
  return component;
};
