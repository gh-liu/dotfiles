import { homedir } from "node:os";
import { isAbsolute, relative, resolve, sep } from "node:path";
import { pathToFileURL } from "node:url";
import type { Usage } from "@earendil-works/pi-ai";
import { highlightCode, type Theme, type ThemeColor } from "@earendil-works/pi-coding-agent";
import { getCapabilities, hyperlink } from "@earendil-works/pi-tui";
import { ARGS_TRUNCATED_SUFFIX } from "../../domain/bounds.ts";
import type { RunStatus, Thinking, ToolCallEntry } from "../../domain/types.ts";
import { badgeIcon } from "./role-icons.ts";
import { formatJsForDisplay } from "./format-js.ts";

export const THINKING_COLOR: Record<Thinking, ThemeColor> = {
  off: "thinkingOff",
  minimal: "thinkingMinimal",
  low: "thinkingLow",
  medium: "thinkingMedium",
  high: "thinkingHigh",
  xhigh: "thinkingXhigh",
  max: "thinkingMax",
};

/** Strip terminal escape sequences and control characters while keeping newlines and Unicode. */
export function display(text: string): string {
  return text
    .replace(/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, "")
    .replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, "")
    .replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f]/g, "")
    .replace(/\t/g, "   ");
}

export function formatBadge(badge: string, theme: Theme): string {
  const icon = badgeIcon(badge);
  const shown = icon === badge ? display(icon) : icon;
  return theme.fg("muted", shown);
}

export function summarizeTask(task: string, limit = 120): string {
  const firstLine = task.split(/\r?\n/).map((line) => line.trim()).find(Boolean) ?? "Oracle consultation";
  return firstLine.length > limit ? `${firstLine.slice(0, limit - 3)}…` : firstLine;
}

export function duration(ms: number): string {
  const safeMs = Math.max(0, ms);
  if (safeMs < 1000) return `${Math.round(safeMs)}ms`;
  const seconds = safeMs / 1000;
  if (seconds < 59.95) return `${seconds.toFixed(1)}s`;
  const totalSeconds = Math.round(seconds);
  const hours = Math.floor(totalSeconds / 3600);
  const mins = Math.floor((totalSeconds % 3600) / 60);
  const rem = totalSeconds % 60;
  return hours > 0 ? `${hours}h ${mins}m ${rem}s` : `${mins}m ${rem}s`;
}

export function durationColor(ms: number, kind: "thinking" | "tool"): "warning" | "dim" {
  const threshold = kind === "thinking" ? 30_000 : 5_000;
  return ms >= threshold ? "warning" : "dim";
}

export function formatTokens(count: number): string {
  if (count < 1000) return `${count}`;
  if (count < 10_000) return `${(count / 1000).toFixed(1)}k`;
  if (count < 1_000_000) return `${Math.round(count / 1000)}k`;
  return `${(count / 1_000_000).toFixed(1)}M`;
}

export function formatCost(cost: number): string {
  if (cost < 0.0001) return "<$0.0001";
  if (cost >= 0.01) return `$${cost.toFixed(2)}`;
  return `$${cost.toFixed(4).replace(/0+$/, "").replace(/\.$/, "")}`;
}

export function formatTokenUsage(usage: Usage | undefined, theme: Theme): string[] {
  if (!usage) return [];
  const segments: string[] = [];
  const io: string[] = [];
  if (usage.input > 0) io.push(`↑${formatTokens(usage.input)}`);
  const reasoning = usage.reasoning !== undefined && Number.isFinite(usage.reasoning) && usage.reasoning > 0
    ? usage.reasoning
    : undefined;
  if (usage.output > 0) {
    io.push(`↓${formatTokens(usage.output)}${reasoning ? ` (${formatTokens(reasoning)} thinking)` : ""}`);
  } else if (reasoning) {
    io.push(`${formatTokens(reasoning)} thinking`);
  }
  if (io.length) segments.push(theme.fg("muted", io.join(" ")));
  if (usage.cacheRead > 0) segments.push(theme.fg("dim", `${formatTokens(usage.cacheRead)} cached`));
  if (usage.cacheWrite > 0) segments.push(theme.fg("dim", `${formatTokens(usage.cacheWrite)} cache-write`));
  return segments;
}

/** Highlight matched inline code spans (`code` or ``code``) on a single line without touching fences. */
export function styleInlineBackticks(line: string, baseColor: "thinkingText" | "text", theme: Theme): string {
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

export function shortenPath(raw: string, cwd?: string): string {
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

/** Compact 6-char session ID prefix for visually linking new and resumed subagent runs. */
export function shortSessionId(sessionId: string): string {
  return display(sessionId).trim().slice(0, 6);
}

/** Show only `<id>.jsonl` for timestamped child-session files to keep the footer compact. */
export function shortenSessionPath(raw: string): string {
  const normalized = raw.replaceAll("\\", "/");
  const match = normalized.match(/(?:^|\/)sessions\/(?:subagents|scout|oracle)\/\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}-\d{3}Z_([^/]+)$/);
  return match ? match[1] : shortenPath(raw);
}

export function linkPath(styledText: string, rawPath: string, cwd?: string): string {
  if (!getCapabilities().hyperlinks) return styledText;
  const trimmed = rawPath.trim();
  if (!trimmed) return styledText;
  const home = homedir();
  const expanded = trimmed === "~"
    ? home
    : trimmed.startsWith("~/") || trimmed.startsWith(`~${sep}`)
      ? `${home}${trimmed.slice(1)}`
      : trimmed;
  const abs = isAbsolute(expanded) ? expanded : cwd ? resolve(cwd, expanded) : resolve(expanded);
  return hyperlink(styledText, pathToFileURL(abs).href);
}

export function boldTitle(theme: Theme, text: string): string {
  const styled = typeof theme.bold === "function" ? theme.bold(text) : text;
  return theme.fg("toolTitle", styled);
}

export function statusIconAndColor(status: RunStatus): {
  icon: string;
  color: "error" | "success" | "warning" | "muted";
} {
  const icon = { running: "…", ok: "✓", error: "✗", cancelled: "⊘" }[status];
  const color = status === "error" ? "error" : status === "ok" ? "success" : status === "running" ? "warning" : "muted";
  return { icon, color };
}

export function singleLine(text: string): string {
  return display(text).replace(/\r?\n+/g, " ").trim();
}

function clipInline(text: string, limit: number, expanded: boolean): string {
  const clean = singleLine(text);
  if (expanded || clean.length <= limit) return clean;
  return `${clean.slice(0, limit - 1)}…`;
}

export function parseJsonObject(raw: string): Record<string, unknown> | undefined {
  if (!raw || raw[0] !== "{") return undefined;
  try {
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? (parsed as Record<string, unknown>)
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

function highlightInlineBash(cmd: string, theme: Theme): string {
  try {
    return highlightCode(cmd, "bash")[0] ?? theme.fg("toolOutput", cmd);
  } catch {
    return theme.fg("toolOutput", cmd);
  }
}

export function highlightJsLines(code: string, theme: Theme): string[] {
  const clean = display(formatJsForDisplay(code));
  try {
    return highlightCode(clean, "javascript");
  } catch {
    return clean.split("\n").map((line) => theme.fg("dim", line));
  }
}

function summarizeNestedChildren(children: ToolCallEntry[], runningParent: boolean, theme: Theme): string {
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

function summarizeCodemodeScript(rawCode: string, codeLines: number | undefined, noClip: boolean): string {
  const code = rawCode.endsWith(ARGS_TRUNCATED_SUFFIX)
    ? rawCode.slice(0, -ARGS_TRUNCATED_SUFFIX.length)
    : rawCode;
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
  const lines = code
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith("// @options:"));
  const comment = lines[0]?.startsWith("//") ? lines[0].replace(/^\/\/\s*/, "").trim() : "";
  if (comment) return clipInline(comment, 72, noClip);
  const totalLines = codeLines ?? (code ? code.split(/\r?\n/).length : 0);
  return totalLines > 0 ? `· ${totalLines} line${totalLines === 1 ? "" : "s"}` : "";
}

export function formatToolCall(
  call: ToolCallEntry,
  theme: Theme,
  expanded: boolean,
  cwd?: string,
  nestedChildren?: ToolCallEntry[],
  linkPaths = false,
  clipInlineArgs = !expanded,
): string {
  const parsed = parseJsonObject(call.argsJson);
  const formatPath = (rawPath: string) => {
    const styled = theme.fg("syntaxVariable", singleLine(shortenPath(rawPath, cwd)));
    return linkPaths ? linkPath(styled, rawPath, cwd) : styled;
  };
  if (call.name === "codemode") {
    if (nestedChildren && nestedChildren.length > 0) {
      const summary = summarizeNestedChildren(nestedChildren, call.status === "running", theme);
      return `${boldTitle(theme, "codemode")}${summary ? ` ${summary}` : ""}`;
    }
    const rawCode = parsed && typeof parsed.code === "string" ? parsed.code : "";
    const summary = summarizeCodemodeScript(rawCode, call.codeLines, !clipInlineArgs);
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
          const clipped = clipInlineArgs && clean.length > 80;
          const cmd = clipped ? `${clean.slice(0, 79)}…` : clean;
          const suffix = stripped
            ? expanded
              ? theme.fg("muted", ARGS_TRUNCATED_SUFFIX)
              : clipped ? "" : theme.fg("muted", "…")
            : "";
          return `${boldTitle(theme, "bash")} ${theme.fg("bashMode", "$ ")}${highlightInlineBash(cmd, theme)}${suffix}`;
        }
        break;
      }
      case "read": {
        const rawPath = typeof parsed.path === "string"
          ? parsed.path
          : typeof parsed.file_path === "string" ? parsed.file_path : undefined;
        if (rawPath) {
          const range = formatReadRange(parsed.offset, parsed.limit);
          return `${boldTitle(theme, "read")} ${formatPath(rawPath)}${range ? theme.fg("syntaxNumber", range) : ""}`;
        }
        break;
      }
      case "write":
      case "edit": {
        const rawPath = typeof parsed.path === "string"
          ? parsed.path
          : typeof parsed.file_path === "string" ? parsed.file_path : undefined;
        if (rawPath) {
          return `${boldTitle(theme, call.name)} ${formatPath(rawPath)}`;
        }
        break;
      }
      case "ls": {
        const rawPath = typeof parsed.path === "string" && parsed.path.trim()
          ? parsed.path.trim()
          : typeof parsed.file_path === "string" && parsed.file_path.trim()
            ? parsed.file_path.trim()
            : ".";
        return `${boldTitle(theme, "ls")} ${formatPath(rawPath)}`;
      }
      case "grep": {
        if (typeof parsed.pattern === "string") {
          const pat = clipInline(parsed.pattern, 48, !clipInlineArgs);
          const trimmedPath = typeof parsed.path === "string" ? parsed.path.trim() : "";
          const inPath = trimmedPath ? ` ${theme.fg("dim", "in")} ${formatPath(trimmedPath)}` : "";
          return `${boldTitle(theme, "grep")} ${theme.fg("syntaxString", `/${pat}/`)}${inPath}`;
        }
        break;
      }
      case "find": {
        if (typeof parsed.pattern === "string") {
          const trimmedPath = typeof parsed.path === "string" ? parsed.path.trim() : "";
          const inPath = trimmedPath ? ` ${theme.fg("dim", "in")} ${formatPath(trimmedPath)}` : "";
          return `${boldTitle(theme, "find")} ${theme.fg("syntaxString", clipInline(parsed.pattern, 48, !clipInlineArgs))}${inPath}`;
        }
        break;
      }
    }
  }

  const cleanArgs = singleLine(call.argsJson);
  const args = !clipInlineArgs || cleanArgs.length <= 80 ? cleanArgs : `${cleanArgs.slice(0, 77)}…`;
  return `${boldTitle(theme, singleLine(call.name))}${args ? ` ${theme.fg("muted", args)}` : ""}`;
}
