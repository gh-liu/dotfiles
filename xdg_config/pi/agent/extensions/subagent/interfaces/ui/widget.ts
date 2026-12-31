import type { ExtensionAPI, ExtensionContext, Theme } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth, type Component, type TUI } from "@earendil-works/pi-tui";
import type { ToolCallEntry } from "../../domain/types.ts";
import { boldTitle, duration, formatBadge, formatToolCall, shortSessionId, singleLine, statusIconAndColor, THINKING_COLOR } from "./format.ts";
import { SHIMMER_FRAME_MS, shimmerText } from "./shimmer.ts";
import { formatRoleName } from "./role-icons.ts";
import { resolveWidgetEnabled, selectVisibleRuns, SubagentWidgetStore, type WidgetRun } from "./widget-state.ts";

export const WIDGET_KEY = "subagent-runs";
export const MAX_VISIBLE_RUNS = 5;
const SEPARATOR = " · ";
const LAYOUT_WARNING = "Subagent widget hidden: unrecognized Pi fullscreen layout. Update ui/widget.ts for this Pi version.";

export function formatRunActivity(run: WidgetRun, theme: Theme, now = Date.now()): string {
  const { details } = run;
  switch (run.status) {
    case "ok": {
      const count = details?.toolCount;
      return count ? `Done (${count} ${count === 1 ? "tool" : "tools"})` : "Done";
    }
    case "cancelled": return "Cancelled";
    case "error": return run.error || "Failed";
  }

  const running = details?.entries.filter((entry): entry is ToolCallEntry => entry.kind === "tool" && entry.status === "running") ?? [];
  const ids = new Set(running.map((entry) => entry.id));
  const roots = running.filter((entry) => !entry.parentId || !ids.has(entry.parentId));
  const latest = roots.at(-1);
  if (!latest) {
    const activity = details?.activity;
    return activity === "Thinking"
      ? shimmerText("Thinking…", theme, undefined, now)
      : singleLine(activity ?? "") || "Starting…";
  }
  const nested = latest.name === "codemode" ? running.filter((entry) => entry.parentId === latest.id) : [];
  const child = nested.at(-1);
  const cwd = details?.effectiveCwd ?? run.cwd;
  const text = child
    ? `codemode${SEPARATOR}${formatToolCall(child, theme, false, cwd, undefined, false, false)}`
    : formatToolCall(latest, theme, false, cwd, undefined, false, false);
  const extra = roots.length - 1 + Math.max(0, nested.length - 1);
  return extra ? `${text} (+${extra})` : text;
}

export function renderWidgetRow(run: WidgetRun, width: number, theme: Theme, now = Date.now()): string {
  const { icon, color } = statusIconAndColor(run.status);
  const marker = theme.fg(color, run.status === "running" ? "●" : icon);
  const elapsed = theme.fg("dim", duration(run.durationMs ?? now - run.startedAt));
  const budget = width - visibleWidth(marker) - 1 - visibleWidth(SEPARATOR + elapsed);
  if (budget < 1) return truncateToWidth(`${marker} ${elapsed}`, width, "");

  const separator = theme.fg("dim", SEPARATOR);
  const name = boldTitle(theme, formatRoleName(run.toolName));
  const badge = run.toolName === "oracle" ? (run.blind ? "Blind" : "") : (run.readOnly ? "Read-only" : "");
  const effectiveModel = run.details?.effectiveModel;
  const model = effectiveModel ?? run.modelOverride;
  const thinking = run.details?.effectiveThinking;
  const resumedTag = run.resumed
    ? [
        formatBadge("Resumed", theme),
        run.turnNumber !== undefined && run.turnNumber > 1 ? theme.fg("dim", `#${run.turnNumber}`) : "",
        run.sessionId ? theme.fg("dim", shortSessionId(run.sessionId)) : "",
      ].filter(Boolean).join(" ")
    : "";
  const badgeTag = [resumedTag, badge ? formatBadge(badge, theme) : ""].filter(Boolean).join(separator);
  const modelTag = model ? theme.fg("accent", singleLine(model)) : "";
  const thinkingTag = thinking ? theme.fg(THINKING_COLOR[thinking], thinking) : "";

  const activity = formatRunActivity(run, theme, now);
  const activityWidth = visibleWidth(activity);
  const titleWidth = visibleWidth(run.title);
  const titlePrefix = titleWidth ? ": " : "";
  const activityPrefixWidth = SEPARATOR.length;
  // Drop optional metadata before it takes away all readable task or activity text.
  const minBodyWidth = titlePrefix.length + Math.min(titleWidth, 3)
    + (activityWidth ? activityPrefixWidth + Math.min(activityWidth, 6) : 0);
  const label = [
    [name, badgeTag, modelTag, thinkingTag],
    [name, badgeTag, thinkingTag],
    [name, badgeTag],
  ].map((parts) => parts.filter(Boolean).join(separator))
    .find((candidate) => visibleWidth(candidate) + minBodyWidth <= budget) ?? name;

  const remaining = budget - visibleWidth(label) - titlePrefix.length;
  const shared = remaining - activityPrefixWidth;
  // Let either field use spare columns, but don't let a long task or tool argument hide the other.
  const activityBudget = shared > Math.min(titleWidth, 3) && activityWidth
    ? Math.min(activityWidth, Math.max(Math.floor(shared / 2), shared - titleWidth))
    : 0;
  const titleBudget = remaining - (activityBudget ? activityPrefixWidth + activityBudget : 0);
  const title = titleWidth && titleBudget > 0 ? titlePrefix + truncateToWidth(run.title, titleBudget, "…") : "";
  const live = activityBudget > 0 ? separator + truncateToWidth(activity, activityBudget, "…") : "";
  return `${marker} ${truncateToWidth(label, budget, "…")}${title}${live}${separator}${elapsed}`;
}

function renderSummary(selection: ReturnType<typeof selectVisibleRuns>, width: number, theme: Theme): string {
  const { hiddenRunning, hiddenDone, hiddenFailed } = selection;
  const counts = [[hiddenRunning, "running"], [hiddenDone, "done"], [hiddenFailed, "failed"]] as const;
  const breakdown = counts.filter(([count]) => count > 0).map(([count, label]) => `${count} ${label}`).join(", ");
  return theme.fg("muted", truncateToWidth(`… +${hiddenRunning + hiddenDone + hiddenFailed} more (${breakdown})`, width));
}

/** Rows the widget may use, or `undefined` when the fullscreen layout is not the one this was written against. */
function availableRows(tui: TUI, widget: Component, width: number): number | undefined {
  if (tui.mode !== "fullscreen") return 0;
  // Pi 1.8 mounts the transcript first, then the six dock containers in display order.
  // Leave a transcript row so adding the widget cannot shrink any existing dock component.
  const [, pending, status, above, editor, below, footer] = tui.children;
  if (tui.children.length !== 7 || !above || !("children" in above) || !Array.isArray(above.children)) return undefined;
  const siblings: readonly Component[] = above.children;
  if (!siblings.includes(widget)) return undefined;
  const otherDock = [pending, status, ...siblings.filter((child) => child !== widget), below, footer];
  const dockRows = otherDock.reduce((rows, component) => rows + component.render(width).length, 0)
    + Math.max(3, editor.render(width).length);
  return Math.max(0, tui.terminal.rows - dockRows - 1);
}

export function registerSubagentWidget(pi: ExtensionAPI): void {
  const store = new SubagentWidgetStore();
  let session: ExtensionContext | undefined;
  let tui: TUI | undefined;
  let shimmerTimer: ReturnType<typeof setInterval> | undefined;
  let layoutWarned = false;

  const isCurrent = (ctx: ExtensionContext) => ctx.mode === "tui" && ctx.sessionManager === session?.sessionManager;
  const stopClock = () => {
    if (shimmerTimer !== undefined) {
      clearInterval(shimmerTimer);
      shimmerTimer = undefined;
    }
  };
  const syncClock = () => {
    if (tui && store.hasThinking && !process.env.NO_COLOR) {
      if (shimmerTimer === undefined) {
        shimmerTimer = setInterval(() => tui?.requestRender(), SHIMMER_FRAME_MS);
        shimmerTimer.unref?.();
      }
    } else {
      stopClock();
    }
  };
  const unmount = () => {
    stopClock();
    if (tui) session?.ui.setWidget(WIDGET_KEY, undefined);
    tui = undefined;
  };
  const sync = (ctx: ExtensionContext) => {
    if (!store.active) {
      unmount();
      return;
    }
    if (tui) {
      syncClock();
      tui.requestRender();
      return;
    }
    ctx.ui.setWidget(WIDGET_KEY, (currentTui, theme) => {
      tui = currentTui;
      syncClock();
      const widget: Component = {
        invalidate() {},
        render(width) {
          const rows = availableRows(currentTui, widget, width);
          if (rows === undefined && !layoutWarned) {
            layoutWarned = true;
            // Notifying mounts a component, so defer it until this render pass finishes.
            queueMicrotask(() => ctx.ui.notify(LAYOUT_WARNING, "warning"));
          }
          if (!rows) return [];
          const runs = store.runs;
          const limit = Math.min(MAX_VISIBLE_RUNS, rows);
          const summarize = runs.length > limit && rows > 1;
          const selection = selectVisibleRuns(runs, summarize ? Math.min(limit, rows - 1) : limit);
          const now = Date.now();
          const lines = selection.visible.map((run) => renderWidgetRow(run, width, theme, now));
          if (summarize) lines.push(renderSummary(selection, width, theme));
          return lines;
        },
      };
      return widget;
    }, { placement: "aboveEditor" });
  };

  pi.on("session_start", (_event, ctx) => {
    if (ctx.mode !== "tui") return;
    unmount();
    store.clear();
    const setting = resolveWidgetEnabled(pi.getSettings());
    session = setting.enabled ? ctx : undefined;
    if (setting.warning) ctx.ui.notify(setting.warning, "warning");
  });
  pi.on("tool_execution_start", (event, ctx) => {
    if (isCurrent(ctx) && store.start(event, ctx.cwd)) sync(ctx);
  });
  pi.on("tool_execution_update", (event, ctx) => {
    if (isCurrent(ctx) && store.update(event)) sync(ctx);
  });
  pi.on("tool_execution_end", (event, ctx) => {
    if (isCurrent(ctx) && store.end(event)) sync(ctx);
  });
  const clear = (_event: unknown, ctx: ExtensionContext) => {
    if (!isCurrent(ctx)) return;
    store.clear();
    unmount();
  };
  // Finished rows stay until every call in the batch has ended, including calls that fail before running.
  pi.on("turn_end", clear);
  pi.on("agent_end", clear);
  pi.on("agent_settled", clear);
  pi.on("session_shutdown", (event, ctx) => {
    if (!isCurrent(ctx)) return;
    clear(event, ctx);
    session = undefined;
  });
}
