import { homedir } from "node:os";
import { isAbsolute, relative, sep } from "node:path";
import type { Usage } from "@earendil-works/pi-ai";
import { getMarkdownTheme, highlightCode, keyHint, truncateToVisualLines, type Theme, type ThemeColor, type ToolDefinition } from "@earendil-works/pi-coding-agent";
import { Container, Markdown, Spacer, Text, visibleWidth, wrapTextWithAnsi, type Component } from "@earendil-works/pi-tui";
import { ARGS_TRUNCATED_SUFFIX, type Activity, type Details, type Request, type Thinking } from "./runner.ts";

const THINKING_COLOR: Record<Thinking, ThemeColor> = {
  off: "thinkingOff",
  minimal: "thinkingMinimal",
  low: "thinkingLow",
  medium: "thinkingMedium",
  high: "thinkingHigh",
  xhigh: "thinkingXhigh",
  max: "thinkingMax",
};

// The public truncator handles wrapped lines; clipping is recalculated at the actual render width.
function preview(text: string, limit: number, hint: (hidden: number) => string): Component {
  return {
    render(width) {
      const { visualLines, skippedCount } = truncateToVisualLines(text, limit, width, 0, "start");
      return skippedCount ? [...visualLines, ...new Text(hint(skippedCount), 0, 0).render(width)] : visualLines;
    },
    invalidate() {},
  };
}

// Prefix wrapped visual lines with a closed rounded vertical gutter (╭─ / │  / ╰─; single line ╰─).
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
        const wrapped = line ? wrapTextWithAnsi(line, contentWidth) : [""];
        visual.push(...wrapped);
      }
      if (visual.length === 0) return [];
      if (visual.length === 1) return [`${last}${visual[0]}`];
      return visual.map((line, i) => `${i === 0 ? first : i === visual.length - 1 ? last : mid}${line}`);
    },
    invalidate() {},
  };
}

// Escape terminal controls from model/tool supplied text, retaining newlines and normal Unicode.
function display(text: string): string {
  return text.replace(/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, "")
    .replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, "")
    .replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f]/g, "").replace(/\t/g, "   ");
}

function duration(ms: number): string {
  const safeMs = Math.max(0, ms);
  if (safeMs < 1000) return `${Math.round(safeMs)}ms`;
  const seconds = safeMs / 1000;
  if (seconds < 59.95) return `${seconds.toFixed(1)}s`;
  const mins = Math.floor(seconds / 60);
  const rem = Math.round(seconds % 60);
  return rem === 60 ? `${mins + 1}m 0s` : `${mins}m ${rem}s`;
}

function formatTokens(count: number): string {
  if (count < 1000) return `${count}`;
  if (count < 10_000) return `${(count / 1000).toFixed(1)}k`;
  if (count < 1_000_000) return `${Math.round(count / 1000)}k`;
  return `${(count / 1_000_000).toFixed(1)}M`;
}

function formatCost(cost: number): string {
  if (cost < 0.0001) return "<$0.0001";
  if (cost >= 0.01) return `$${cost.toFixed(2)}`;
  return `$${cost.toFixed(4).replace(/0+$/, "").replace(/\.$/, "")}`;
}

function formatTokenUsage(usage: Usage | undefined, theme: Theme): string[] {
  if (!usage) return [];
  const segments: string[] = [];
  const io: string[] = [];
  if (usage.input > 0) io.push(`↑${formatTokens(usage.input)}`);
  if (usage.output > 0) io.push(`↓${formatTokens(usage.output)}`);
  if (io.length) segments.push(theme.fg("muted", io.join(" ")));
  if (usage.cacheRead > 0) segments.push(theme.fg("dim", `${formatTokens(usage.cacheRead)} cached`));
  if (usage.cacheWrite > 0) segments.push(theme.fg("dim", `${formatTokens(usage.cacheWrite)} cache-write`));
  return segments;
}

// Highlight matched inline code spans (`code` or ``code``) on a single line without touching fences.
function styleInlineBackticks(line: string, baseColor: "thinkingText" | "text", theme: Theme): string {
  const regex = /(?<!`)(?:``(?:(?!``)[^\n])+``|`[^`\n]+`)(?!`)/g;
  let result = "";
  let lastIndex = 0;
  for (const match of line.matchAll(regex)) {
    const start = match.index ?? 0;
    if (start > lastIndex) result += theme.fg(baseColor, line.slice(lastIndex, start));
    result += theme.fg("mdCode", match[0]);
    lastIndex = start + match[0].length;
  }
  if (lastIndex < line.length) result += theme.fg(baseColor, line.slice(lastIndex));
  return result || (line ? theme.fg(baseColor, line) : "");
}

function durationColor(ms: number, kind?: Activity["kind"]): "warning" | "dim" {
  const threshold = kind === "thinking" ? 30_000 : 5_000;
  return ms >= threshold ? "warning" : "dim";
}

function shortenPath(raw: string, cwd?: string): string {
  if (cwd && isAbsolute(raw)) {
    const rel = relative(cwd, raw);
    if (!rel) return ".";
    if (!/^\.\.(?:[\\/]|$)/.test(rel) && !isAbsolute(rel)) return rel;
  }
  const home = homedir();
  if (home && home !== "/" && home !== sep) {
    if (raw === home) return "~";
    if (raw.startsWith(`${home}/`) || raw.startsWith(`${home}${sep}`)) {
      return `~${raw.slice(home.length)}`;
    }
  }
  return raw;
}

function boldTitle(theme: Theme, text: string): string {
  const styled = typeof theme.bold === "function" ? theme.bold(text) : text;
  return theme.fg("toolTitle", styled);
}

function statusIconAndColor(status: Activity["status"]): { icon: string; color: "error" | "success" | "warning" | "muted" } {
  const icon = { running: "…", ok: "✓", error: "✗", cancelled: "⊘" }[status];
  const color = status === "error" ? "error" : status === "ok" ? "success" : status === "running" ? "warning" : "muted";
  return { icon, color };
}

function singleLine(text: string): string {
  return display(text).replace(/\r?\n+/g, " ").trim();
}

function clipInline(text: string, limit: number, expanded: boolean): string {
  const clean = singleLine(text);
  if (expanded || clean.length <= limit) return clean;
  return `${clean.slice(0, limit - 1)}…`;
}

function parseJsonObject(raw: string): Record<string, unknown> | undefined {
  if (!raw || raw[0] !== "{") return undefined;
  try {
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? parsed as Record<string, unknown>
      : undefined;
  } catch {
    return undefined;
  }
}

function formatReadRange(offset: unknown, limit: unknown): string {
  const start = typeof offset === "number" && Number.isFinite(offset) && offset >= 1 ? Math.floor(offset) : undefined;
  const count = typeof limit === "number" && Number.isFinite(limit) && limit >= 1 ? Math.floor(limit) : undefined;
  if (start !== undefined && count !== undefined) return `:${start}-${start + count - 1}`;
  if (start !== undefined) return `:${start}+`;
  if (count !== undefined) return `:1-${count}`;
  return "";
}

function summarizeNestedChildren(children: Activity[], runningParent: boolean, theme: Theme): string {
  if (runningParent) {
    const runningCount = children.filter((c) => c.status === "running").length;
    const doneCount = children.length - runningCount;
    const parts: string[] = [];
    if (runningCount > 0) parts.push(theme.fg("warning", `${runningCount} running`));
    if (doneCount > 0) parts.push(theme.fg("muted", `${doneCount} done`));
    return parts.length ? `${theme.fg("dim", "·")} ${parts.join(theme.fg("dim", ", "))}` : "";
  }
  const counts = new Map<string, number>();
  let failed = 0;
  for (const child of children) {
    counts.set(child.name, (counts.get(child.name) ?? 0) + 1);
    if (child.status === "error") failed++;
  }
  const entries = [...counts.entries()].map(([name, count]) =>
    count > 1
      ? `${theme.fg("syntaxFunction", singleLine(name))}${theme.fg("dim", ` ×${count}`)}`
      : theme.fg("syntaxFunction", singleLine(name)),
  );
  const comma = theme.fg("dim", ", ");
  const list = entries.length <= 4
    ? entries.join(comma)
    : `${entries.slice(0, 4).join(comma)}${comma}${theme.fg("dim", `+${entries.length - 4}`)}`;
  const failPart = failed > 0 ? `${theme.fg("dim", "; ")}${theme.fg("error", `${failed} failed`)}` : "";
  return `${theme.fg("muted", "(")}${list}${failPart}${theme.fg("muted", ")")}`;
}

function summarizeCodemodeScript(rawCode: string, codeLines: number | undefined, expanded: boolean): string {
  const code = rawCode.endsWith(ARGS_TRUNCATED_SUFFIX) ? rawCode.slice(0, -ARGS_TRUNCATED_SUFFIX.length) : rawCode;
  const calls: string[] = [];
  const seen = new Set<string>();
  for (const match of code.matchAll(/\b(models|tools)\.([a-zA-Z0-9_]+)/g)) {
    const label = match[1] === "models" ? `models.${match[2]}` : match[2];
    if (!seen.has(label)) {
      seen.add(label);
      calls.push(label);
    }
  }
  if (calls.length > 0) {
    const list = calls.length <= 4 ? calls.join(", ") : `${calls.slice(0, 4).join(", ")}, +${calls.length - 4}`;
    return `(${list})`;
  }
  const lines = code.split(/\r?\n/).map((line) => line.trim()).filter((line) => line && !line.startsWith("// @options:"));
  const comment = lines[0]?.startsWith("//") ? lines[0].replace(/^\/\/\s*/, "").trim() : "";
  if (comment) return clipInline(comment, 72, expanded);
  const totalLines = codeLines ?? (code ? code.split(/\r?\n/).length : 0);
  return totalLines > 0 ? `· ${totalLines} line${totalLines === 1 ? "" : "s"}` : "";
}

function formatToolCall(
  call: Activity,
  theme: Theme,
  expanded: boolean,
  cwd?: string,
  nestedChildren?: Activity[],
): string {
  const parsed = parseJsonObject(call.args);
  if (call.name === "codemode") {
    if (nestedChildren && nestedChildren.length > 0) {
      const summary = summarizeNestedChildren(nestedChildren, call.status === "running", theme);
      return `${boldTitle(theme, "codemode")}${summary ? ` ${summary}` : ""}`;
    }
    const rawCode = parsed && typeof parsed.code === "string" ? parsed.code : "";
    const summary = summarizeCodemodeScript(rawCode, call.codeLines, expanded);
    if (summary) return `${boldTitle(theme, "codemode")} ${theme.fg("muted", summary)}`;
    if (call.argsTruncated) return `${boldTitle(theme, "codemode")} ${theme.fg("muted", "· truncated")}`;
    return boldTitle(theme, "codemode");
  }
  if (parsed) {
    switch (call.name) {
      case "bash": {
        if (typeof parsed.command === "string") {
          const stripped = parsed.command.endsWith(ARGS_TRUNCATED_SUFFIX);
          const rawCmd = stripped ? parsed.command.slice(0, -ARGS_TRUNCATED_SUFFIX.length) : parsed.command;
          const clean = singleLine(rawCmd);
          const cmd = expanded || clean.length <= 80 ? clean : `${clean.slice(0, 79)}…`;
          const suffix = stripped
            ? expanded
              ? theme.fg("muted", ARGS_TRUNCATED_SUFFIX)
              : clean.length <= 80 ? theme.fg("muted", "…") : ""
            : "";
          return `${boldTitle(theme, "bash")} ${theme.fg("bashMode", "$ ")}${highlightInlineBash(cmd, theme)}${suffix}`;
        }
        break;
      }
      case "read": {
        const rawPath = typeof parsed.path === "string" ? parsed.path : typeof parsed.file_path === "string" ? parsed.file_path : undefined;
        if (rawPath) {
          const range = formatReadRange(parsed.offset, parsed.limit);
          return `${boldTitle(theme, "read")} ${theme.fg("syntaxVariable", singleLine(shortenPath(rawPath, cwd)))}${range ? theme.fg("syntaxNumber", range) : ""}`;
        }
        break;
      }
      case "write":
      case "edit": {
        const rawPath = typeof parsed.path === "string" ? parsed.path : typeof parsed.file_path === "string" ? parsed.file_path : undefined;
        if (rawPath) {
          return `${boldTitle(theme, call.name)} ${theme.fg("syntaxVariable", singleLine(shortenPath(rawPath, cwd)))}`;
        }
        break;
      }
      case "ls": {
        const rawPath = typeof parsed.path === "string" && parsed.path.trim()
          ? parsed.path.trim()
          : typeof parsed.file_path === "string" && parsed.file_path.trim()
            ? parsed.file_path.trim()
            : ".";
        return `${boldTitle(theme, "ls")} ${theme.fg("syntaxVariable", singleLine(shortenPath(rawPath, cwd)))}`;
      }
      case "grep": {
        if (typeof parsed.pattern === "string") {
          const pat = clipInline(parsed.pattern, 48, expanded);
          const trimmedPath = typeof parsed.path === "string" ? parsed.path.trim() : "";
          const inPath = trimmedPath ? ` ${theme.fg("dim", "in")} ${theme.fg("syntaxVariable", singleLine(shortenPath(trimmedPath, cwd)))}` : "";
          return `${boldTitle(theme, "grep")} ${theme.fg("syntaxString", `/${pat}/`)}${inPath}`;
        }
        break;
      }
      case "find": {
        if (typeof parsed.pattern === "string") {
          const trimmedPath = typeof parsed.path === "string" ? parsed.path.trim() : "";
          const inPath = trimmedPath ? ` ${theme.fg("dim", "in")} ${theme.fg("syntaxVariable", singleLine(shortenPath(trimmedPath, cwd)))}` : "";
          return `${boldTitle(theme, "find")} ${theme.fg("syntaxString", clipInline(parsed.pattern, 48, expanded))}${inPath}`;
        }
        break;
      }
    }
  }
  const cleanArgs = singleLine(call.args);
  const args = expanded || cleanArgs.length <= 80 ? cleanArgs : `${cleanArgs.slice(0, 77)}…`;
  return `${boldTitle(theme, singleLine(call.name))}${args ? ` ${theme.fg("muted", args)}` : ""}`;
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

function highlightInlineBash(cmd: string, theme: Theme): string {
  try {
    return highlightCode(cmd, "bash")[0] ?? theme.fg("toolOutput", cmd);
  } catch {
    return theme.fg("toolOutput", cmd);
  }
}

function highlightJsLines(code: string, theme: Theme): string[] {
  const clean = display(code.replace(/\r/g, "").trimEnd());
  try {
    return highlightCode(clean, "javascript");
  } catch {
    return clean.split("\n").map((line) => theme.fg("dim", line));
  }
}

interface CallRenderState {
  task?: string;
  taskMarkdown?: Markdown;
}

export function createRenderCall(title: string) {
  return (args: Partial<Pick<Request, "task" | "description">> | undefined, theme: Theme, ctx: Parameters<NonNullable<ToolDefinition["renderCall"]>>[2]) => {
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
      const hint = (hidden: number) => theme.fg("muted", `… (${hidden} more lines, ${keyHint("app.tools.expand", "to expand")})`);
      component.addChild(preview(request, 10, hint));
    }
    return component;
  };
}

export const renderCall = createRenderCall("subagent");

export const renderResult: NonNullable<ToolDefinition<any, Details>["renderResult"]> = (result, options, theme, ctx) => {
  const component = reuseContainer(ctx?.lastComponent);
  const details = result.details;
  const add = (text: string) => component.addChild(new Text(text, 0, 0));
  const calls = details?.calls ?? [];
  const callIds = new Set(calls.map((call) => call.id));
  const childrenByParent = new Map<string, Activity[]>();
  const topLevelCalls: Activity[] = [];
  for (const call of calls) {
    if (call.parentId && callIds.has(call.parentId)) {
      const list = childrenByParent.get(call.parentId) ?? [];
      list.push(call);
      childrenByParent.set(call.parentId, list);
    } else {
      topLevelCalls.push(call);
    }
  }

  const running = topLevelCalls.filter((call) => call.status === "running");
  const completedSlots = Math.max(0, 8 - running.length);
  const selected = new Set([
    ...running.slice(0, 8),
    ...(completedSlots ? topLevelCalls.filter((call) => call.status !== "running").slice(-completedSlots) : []),
  ]);
  const shown = options.expanded ? topLevelCalls : topLevelCalls.filter((call) => selected.has(call));
  if (calls.length || (options.isPartial && details)) component.addChild(new Spacer(1));
  const hidden = (details?.omitted ?? 0) + topLevelCalls.length - shown.length;
  if (hidden) add(theme.fg("muted", `… (${hidden} hidden activities${details?.omitted ? "; full records in child session" : `, ${keyHint("app.tools.expand", "to expand")}`})`));
  const MAX_COLLAPSED_NESTED_RUNNING = 4;
  const shownRunningCount = shown.reduce((acc, call) => {
    let count = !call.kind && call.status === "running" ? 1 : 0;
    const children = childrenByParent.get(call.id);
    if (children) {
      const runningChildren = children.filter((child) => child.status === "running");
      count += options.expanded
        ? runningChildren.length
        : call.status === "running"
          ? Math.min(runningChildren.length, MAX_COLLAPSED_NESTED_RUNNING)
          : 0;
    }
    return acc + count;
  }, 0);
  const hiddenRunning = (details?.running ?? 0) - shownRunningCount;
  if (hiddenRunning > 0) add(theme.fg("muted", `… (${hiddenRunning} more tools running)`));
  const cwd = details?.effectiveCwd ?? ctx?.cwd;
  for (const call of shown) {
    const { icon, color } = statusIconAndColor(call.status);
    if (call.kind === "thinking") {
      const label = call.status === "running" ? "Thinking…" : call.status === "ok" ? "Thought" : "Thinking interrupted";
      const durPart = call.durationMs === undefined
        ? ""
        : `${theme.fg("dim", " · ")}${theme.fg(durationColor(call.durationMs, "thinking"), duration(call.durationMs))}`;
      add(`${theme.fg(color, icon)} ${theme.fg("toolTitle", label)}${durPart}`);
      if (options.expanded && call.args) {
        const trimmedThought = display(call.args).trimEnd();
        if (trimmedThought) {
          const thoughtLines = trimmedThought
            .split("\n")
            .map((line) => styleInlineBackticks(line, "thinkingText", theme));
          component.addChild(gutterBlock(thoughtLines, "  ", "dim", theme, "  "));
        }
      }
      if (options.expanded && call.thinkingTruncated) add(theme.fg("muted", "  … [thinking shortened to 4 KiB; see child session]"));
      continue;
    }
    const nested = childrenByParent.get(call.id);
    add(`${theme.fg(color, icon)} ${formatToolCall(call, theme, options.expanded, cwd, nested)}${call.durationMs === undefined ? "" : theme.fg(durationColor(call.durationMs), ` ${duration(call.durationMs)}`)}`);
    if (options.expanded && call.error) {
      const errorLines = display(call.error)
        .split("\n")
        .filter((line) => line.trim().length > 0)
        .map((line) => theme.fg("error", line));
      if (errorLines.length > 0) component.addChild(gutterBlock(errorLines, "  ", "error", theme));
    }
    if (nested && nested.length > 0) {
      const nestedToShow = options.expanded
        ? nested
        : call.status === "running"
          ? nested.filter((child) => child.status === "running").slice(0, MAX_COLLAPSED_NESTED_RUNNING)
          : [];
      for (const child of nestedToShow) {
        const childStatus = statusIconAndColor(child.status);
        add(`  ${theme.fg(childStatus.color, childStatus.icon)} ${formatToolCall(child, theme, options.expanded, cwd)}${child.durationMs === undefined ? "" : theme.fg(durationColor(child.durationMs), ` ${duration(child.durationMs)}`)}`);
        if (options.expanded && child.error) {
          const childErrorLines = display(child.error)
            .split("\n")
            .filter((line) => line.trim().length > 0)
            .map((line) => theme.fg("error", line));
          if (childErrorLines.length > 0) component.addChild(gutterBlock(childErrorLines, "    ", "error", theme));
        }
      }
    }
    if (options.expanded && call.name === "codemode") {
      const parsed = parseJsonObject(call.args);
      const rawCode = parsed && typeof parsed.code === "string" ? parsed.code : "";
      const strippedSuffix = rawCode.endsWith(ARGS_TRUNCATED_SUFFIX);
      const codeBody = strippedSuffix ? rawCode.slice(0, -ARGS_TRUNCATED_SUFFIX.length) : rawCode;
      if (codeBody.trim()) {
        component.addChild(gutterBlock(highlightJsLines(codeBody, theme), "  ", "dim", theme));
      }
      if (call.argsTruncated || strippedSuffix) {
        add(theme.fg("muted", "  … [script shortened; see child session]"));
      }
    }
  }
  if (options.isPartial && details && !(details.activity === "Thinking" && shown.some((call) => call.kind === "thinking" && call.status === "running"))) {
    add(theme.fg("muted", `… ${details.activity}`));
  }
  const output = display(result.content.filter((part) => part.type === "text").map((part) => part.text).join("\n"));
  if (!options.isPartial && output) {
    component.addChild(new Spacer(1));
    if (options.expanded && !ctx?.isError) {
      const markdownTheme = resolveMarkdownTheme();
      if (markdownTheme) {
        component.addChild(new Markdown(output, 0, 0, markdownTheme));
      } else {
        component.addChild(new Text(theme.fg("toolOutput", output), 0, 0));
      }
    } else {
      const styled = theme.fg(ctx?.isError ? "error" : "toolOutput", output);
      component.addChild(options.expanded ? new Text(styled, 0, 0) : preview(styled, 5,
        (hidden) => theme.fg("muted", `… (${hidden} more lines, ${keyHint("app.tools.expand", "to expand")})`)));
    }
  }
  if (details) {
    component.addChild(new Spacer(1));
    const elapsed = options.isPartial ? Date.now() - details.startedAt : ctx?.durationMs ?? details.durationMs ?? 0;
    const footerParts = [theme.fg("dim", `${options.isPartial ? "Elapsed" : "Took"} ${duration(elapsed)}`)];
    if (details.toolCount) footerParts.push(theme.fg("muted", `${details.toolCount} tool${details.toolCount === 1 ? "" : "s"}`));
    const cost = details.usage?.cost?.total;
    if (cost !== undefined && cost > 0) footerParts.push(theme.fg("text", formatCost(cost)));
    const args = ctx?.args as Partial<Request> | undefined;
    if (args?.readOnly === true) footerParts.push(theme.fg("muted", "Read-only"));
    if (details.effectiveModel && details.effectiveModel !== details.parentModel) {
      footerParts.push(theme.fg("accent", display(details.effectiveModel)));
    }
    if (options.expanded && details.effectiveThinking) {
      const changed = details.requestedThinking && details.requestedThinking !== details.effectiveThinking;
      const thinkingColor = THINKING_COLOR[details.effectiveThinking] ?? "muted";
      footerParts.push(theme.fg(thinkingColor, `Thinking ${changed ? `${details.requestedThinking} → ` : ""}${details.effectiveThinking}`));
    }
    if (options.expanded) footerParts.push(...formatTokenUsage(details.usage, theme));
    add(footerParts.join(theme.fg("dim", " · ")));
    if (details.effectiveCwd && details.parentCwd && details.effectiveCwd !== details.parentCwd) {
      add(theme.fg("dim", `Cwd: ${display(details.effectiveCwd)}`));
    }
    if (details.sessionFile && (ctx?.isError || details.omitted)) add(theme.fg("dim", `Child session: ${display(details.sessionFile)}`));
  }
  return component;
};
