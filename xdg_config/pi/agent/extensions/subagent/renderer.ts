import { homedir } from "node:os";
import { isAbsolute, relative, sep } from "node:path";
import type { Usage } from "@earendil-works/pi-ai";
import { getMarkdownTheme, keyHint, truncateToVisualLines, type ToolDefinition, type Theme } from "@earendil-works/pi-coding-agent";
import { Container, Markdown, Spacer, Text, type Component } from "@earendil-works/pi-tui";
import type { Activity, Details, Request } from "./runner.ts";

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

function formatUsage(usage: Usage | undefined): string {
  if (!usage) return "";
  const segments: string[] = [];
  const io: string[] = [];
  if (usage.input > 0) io.push(`↑${formatTokens(usage.input)}`);
  if (usage.output > 0) io.push(`↓${formatTokens(usage.output)}`);
  if (io.length) segments.push(io.join(" "));
  if (usage.cacheRead > 0) segments.push(`${formatTokens(usage.cacheRead)} cached`);
  if (usage.cacheWrite > 0) segments.push(`${formatTokens(usage.cacheWrite)} cache-write`);
  if (usage.cost?.total > 0) segments.push(formatCost(usage.cost.total));
  return segments.join(" · ");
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

function clipInline(text: string, limit: number, expanded: boolean): string {
  const singleLine = text.replace(/\r?\n+/g, " ").trim();
  if (expanded || singleLine.length <= limit) return singleLine;
  return `${singleLine.slice(0, limit - 1)}…`;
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

function summarizeNestedChildren(children: Activity[], runningParent: boolean): string {
  if (runningParent) {
    const runningCount = children.filter((c) => c.status === "running").length;
    const doneCount = children.length - runningCount;
    const parts: string[] = [];
    if (runningCount > 0) parts.push(`${runningCount} running`);
    if (doneCount > 0) parts.push(`${doneCount} done`);
    return parts.length ? `· ${parts.join(", ")}` : "";
  }
  const counts = new Map<string, number>();
  let failed = 0;
  for (const child of children) {
    counts.set(child.name, (counts.get(child.name) ?? 0) + 1);
    if (child.status === "error") failed++;
  }
  const entries = [...counts.entries()].map(([name, count]) => (count > 1 ? `${name} ×${count}` : name));
  const list = entries.length <= 4 ? entries.join(", ") : `${entries.slice(0, 4).join(", ")}, +${entries.length - 4}`;
  return failed > 0 ? `(${list}; ${failed} failed)` : `(${list})`;
}

function summarizeCodemodeScript(code: string, codeLines: number | undefined, expanded: boolean): string {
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
      const summary = summarizeNestedChildren(nestedChildren, call.status === "running");
      return `${boldTitle(theme, "codemode")}${summary ? ` ${theme.fg("muted", display(summary))}` : ""}`;
    }
    if (parsed && typeof parsed.code === "string") {
      const summary = summarizeCodemodeScript(parsed.code, call.codeLines, expanded);
      if (summary) return `${boldTitle(theme, "codemode")} ${theme.fg("muted", display(summary))}`;
    }
  }
  if (parsed) {
    switch (call.name) {
      case "bash": {
        if (typeof parsed.command === "string") {
          return `${boldTitle(theme, "bash")} ${theme.fg("muted", "$ ")}${theme.fg("toolOutput", display(clipInline(parsed.command, 80, expanded)))}`;
        }
        break;
      }
      case "read": {
        const rawPath = typeof parsed.path === "string" ? parsed.path : typeof parsed.file_path === "string" ? parsed.file_path : undefined;
        if (rawPath) {
          const range = formatReadRange(parsed.offset, parsed.limit);
          return `${boldTitle(theme, "read")} ${theme.fg("accent", display(shortenPath(rawPath, cwd)))}${range ? theme.fg("warning", range) : ""}`;
        }
        break;
      }
      case "write":
      case "edit": {
        const rawPath = typeof parsed.path === "string" ? parsed.path : typeof parsed.file_path === "string" ? parsed.file_path : undefined;
        if (rawPath) {
          return `${boldTitle(theme, call.name)} ${theme.fg("accent", display(shortenPath(rawPath, cwd)))}`;
        }
        break;
      }
      case "ls": {
        const rawPath = typeof parsed.path === "string" && parsed.path.trim()
          ? parsed.path.trim()
          : typeof parsed.file_path === "string" && parsed.file_path.trim()
            ? parsed.file_path.trim()
            : ".";
        return `${boldTitle(theme, "ls")} ${theme.fg("accent", display(shortenPath(rawPath, cwd)))}`;
      }
      case "grep": {
        if (typeof parsed.pattern === "string") {
          const pat = clipInline(parsed.pattern, 48, expanded);
          const trimmedPath = typeof parsed.path === "string" ? parsed.path.trim() : "";
          const inPath = trimmedPath ? ` ${theme.fg("muted", `in ${display(shortenPath(trimmedPath, cwd))}`)}` : "";
          return `${boldTitle(theme, "grep")} ${theme.fg("accent", `/${display(pat)}/`)}${inPath}`;
        }
        break;
      }
      case "find": {
        if (typeof parsed.pattern === "string") {
          const trimmedPath = typeof parsed.path === "string" ? parsed.path.trim() : "";
          const inPath = trimmedPath ? ` ${theme.fg("muted", `in ${display(shortenPath(trimmedPath, cwd))}`)}` : "";
          return `${boldTitle(theme, "find")} ${theme.fg("accent", display(clipInline(parsed.pattern, 48, expanded)))}${inPath}`;
        }
        break;
      }
    }
  }
  const args = expanded || call.args.length <= 80 ? call.args : `${call.args.slice(0, 77)}…`;
  return `${boldTitle(theme, display(call.name))}${args ? ` ${theme.fg("muted", display(args))}` : ""}`;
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

export function createRenderCall(title: string) {
  return (args: Pick<Request, "task"> & { description?: string }, theme: Theme, ctx: Parameters<NonNullable<ToolDefinition["renderCall"]>>[2]) => {
    const component = reuseContainer(ctx?.lastComponent);
    component.addChild(new Text(boldTitle(theme, title), 0, 0));
    const request = display([args.description, args.task].filter(Boolean).join("\n\n"));
    const hint = (hidden: number) => theme.fg("muted", `… (${hidden} more lines, ${keyHint("app.tools.expand", "to expand")})`);
    component.addChild(ctx?.expanded ? new Text(request, 0, 0) : preview(request, 10, hint));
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
  const shownRunningCount = shown.reduce((acc, call) => {
    let count = !call.kind && call.status === "running" ? 1 : 0;
    const children = childrenByParent.get(call.id);
    if (children) count += children.filter((child) => child.status === "running").length;
    return acc + count;
  }, 0);
  const hiddenRunning = (details?.running ?? 0) - shownRunningCount;
  if (hiddenRunning > 0) add(theme.fg("muted", `… (${hiddenRunning} more tools running)`));
  const cwd = details?.effectiveCwd ?? ctx?.cwd;
  for (const call of shown) {
    const { icon, color } = statusIconAndColor(call.status);
    if (call.kind === "thinking") {
      const label = call.status === "running" ? "Thinking…" : call.status === "ok" ? "Thought" : "Thinking interrupted";
      add(`${theme.fg(color, icon)} ${theme.fg("toolTitle", label)}${call.durationMs === undefined ? "" : theme.fg("dim", ` · ${duration(call.durationMs)}`)}`);
      if (options.expanded && call.args) component.addChild(new Text(theme.fg("thinkingText", display(call.args)), 2, 0));
      if (options.expanded && call.thinkingTruncated) add(theme.fg("muted", "  … [thinking shortened to 4 KiB; see child session]"));
      continue;
    }
    const nested = childrenByParent.get(call.id);
    add(`${theme.fg(color, icon)} ${formatToolCall(call, theme, options.expanded, cwd, nested)}${call.durationMs === undefined ? "" : theme.fg("dim", ` ${duration(call.durationMs)}`)}`);
    if (nested && nested.length > 0) {
      const nestedToShow = options.expanded
        ? nested
        : call.status === "running"
          ? nested.filter((child) => child.status === "running")
          : [];
      for (const child of nestedToShow) {
        const childStatus = statusIconAndColor(child.status);
        add(`  ${theme.fg(childStatus.color, childStatus.icon)} ${formatToolCall(child, theme, options.expanded, cwd)}${child.durationMs === undefined ? "" : theme.fg("dim", ` ${duration(child.durationMs)}`)}`);
      }
    }
    if (options.expanded && call.name === "codemode") {
      const parsed = parseJsonObject(call.args);
      if (parsed && typeof parsed.code === "string" && parsed.code.trim()) {
        component.addChild(new Text(theme.fg("dim", display(parsed.code.trimEnd())), 2, 0));
        if (call.argsTruncated) {
          add(theme.fg("muted", "  … [script shortened; see child session]"));
        }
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
    const footerParts: string[] = [];
    if (details.readOnly) footerParts.push("Read-only");
    if (details.effectiveModel && details.effectiveModel !== details.parentModel) {
      footerParts.push(display(details.effectiveModel));
    }
    if (details.effectiveThinking) {
      footerParts.push(`Thinking ${details.requestedThinking !== details.effectiveThinking ? `${details.requestedThinking} → ` : ""}${details.effectiveThinking}`);
    }
    if (details.toolCount && details.toolCount > 0) {
      footerParts.push(`${details.toolCount} tool${details.toolCount === 1 ? "" : "s"}`);
    }
    const usageText = formatUsage(details.usage);
    if (usageText) footerParts.push(usageText);
    footerParts.push(`${options.isPartial ? "Elapsed" : "Took"} ${duration(elapsed)}`);
    add(theme.fg("muted", footerParts.join(" · ")));
    if (details.effectiveCwd && details.parentCwd && details.effectiveCwd !== details.parentCwd) {
      add(theme.fg("dim", `Cwd: ${display(details.effectiveCwd)}`));
    }
    if (details.sessionFile && (ctx?.isError || details.omitted)) add(theme.fg("dim", `Child session: ${display(details.sessionFile)}`));
  }
  return component;
};
