import type { ExtensionAPI, ExtensionContext, Theme, ToolExecutionEndEvent, ToolExecutionStartEvent, ToolExecutionUpdateEvent } from "@earendil-works/pi-coding-agent";
import { Container, stripTerminalSequences, visibleWidth, type Component, type TUI } from "@earendil-works/pi-tui";
import { afterEach, expect, test, vi } from "vitest";
import { ARGS_TRUNCATED_SUFFIX } from "../../domain/bounds.ts";
import { createRealTheme } from "../../test-helpers.ts";
import type { Details, ToolCallEntry } from "../../domain/types.ts";
import { SHIMMER_FRAME_MS } from "./shimmer.ts";
import { formatRunActivity, registerSubagentWidget, renderWidgetRow, WIDGET_KEY } from "./widget.ts";
import { resolveWidgetEnabled, selectVisibleRuns, SubagentWidgetStore, type WidgetRun } from "./widget-state.ts";

const theme = { fg: (_color: string, value: string) => value, bold: (value: string) => value } as Theme;
const details = (overrides: Partial<Details> = {}): Details => ({
  status: "running", startedAt: 1000, activity: "Thinking", entries: [], omitted: 0, running: 0, ...overrides,
});
const run = (overrides: Partial<WidgetRun> = {}): WidgetRun => ({
  toolName: "subagent", title: "Review 配置", cwd: "/repo", readOnly: true, status: "running", startedAt: 1000, ...overrides,
});
const call = (id: string, name: string, args: object, parentId?: string): ToolCallEntry => ({
  kind: "tool", id, name, argsJson: JSON.stringify(args), parentId, status: "running", startedAt: 1000,
});
const start = (id: string, toolName = "subagent", parentToolCallId?: string): ToolExecutionStartEvent => ({
  type: "tool_execution_start", toolName, toolCallId: id, parentToolCallId,
  args: { description: `Review ${id}`, readOnly: true, model: "provider/model", task: "\nInspect race\nDetails" },
});
const update = (id: string, snapshot: Details): ToolExecutionUpdateEvent => ({
  type: "tool_execution_update", toolName: "subagent", toolCallId: id, args: {}, partialResult: { details: snapshot },
});
const end = (id: string, result: unknown = {}, isError = false): ToolExecutionEndEvent => ({
  type: "tool_execution_end", toolName: "subagent", toolCallId: id, result, isError,
});

test("widget settings default to on and report invalid values", () => {
  expect(resolveWidgetEnabled(undefined)).toEqual({ enabled: true });
  expect(resolveWidgetEnabled({ subagent: {} })).toEqual({ enabled: true });
  for (const widget of [true, false]) expect(resolveWidgetEnabled({ subagent: { widget } })).toEqual({ enabled: widget });
  for (const subagent of [null, false, [], { widget: "off" }]) {
    expect(resolveWidgetEnabled({ subagent })).toEqual({ enabled: true, warning: expect.any(String) });
  }
});

test("subagent tracks read-only and model overrides", () => {
  const store = new SubagentWidgetStore();
  store.start(start("task", "subagent"), "/repo");
  expect(store.runs).toMatchObject([{ toolName: "subagent", readOnly: true, modelOverride: "provider/model" }]);
});

test("Scout shows a read-only badge before and after updates", () => {
  const store = new SubagentWidgetStore();
  store.start({ ...start("scan", "scout"), args: { description: "Trace" } }, "/repo");
  expect(store.runs).toMatchObject([{ toolName: "scout", title: "Trace", readOnly: true, blind: false }]);
  store.update({ ...update("scan", details({ writeBoundary: "advisory-readonly", uiBadge: "Read-only" })), toolName: "scout" });
  expect(store.runs).toMatchObject([{ toolName: "scout", title: "Trace", readOnly: true, blind: false }]);
});

test("tracks only top-level runs and keeps finished runs until the batch is cleared", () => {
  const store = new SubagentWidgetStore();
  expect(store.start(start("nested", "oracle", "parent"), "/repo", 1000)).toBe(false);
  expect(store.start(start("other", "read"), "/repo", 1000)).toBe(false);
  store.start(start("err"), "/repo", 1000);
  store.start(start("cancelled"), "/repo", 1000);
  store.start(start("last", "oracle"), "/repo", 1000);
  store.end(end("err", { details: {}, content: [{ type: "text", text: "Blocked\nMore info" }] }, true), 1500);
  store.end(end("cancelled", { details: details({ status: "cancelled", durationMs: 300 }) }, true), 1600);
  expect(store.runs).toMatchObject([
    { title: "Review err", status: "error", error: "Blocked", durationMs: 500, readOnly: true },
    { title: "Review cancelled", status: "cancelled", durationMs: 300 },
    { title: "Inspect race", status: "running", readOnly: false, blind: true },
  ]);
  expect(store.update(update("err", details()))).toBe(false);
  store.end({ ...end("last"), toolName: "oracle" });
  expect(store.runs.map(({ status }) => status)).toEqual(["error", "cancelled", "ok"]);
  store.clear();
  expect(store.runs).toEqual([]);
});

test("updates the start timestamp, read-only badge, and oracle blind badge from args and telemetry", () => {
  const store = new SubagentWidgetStore();
  store.start({ ...start("first"), args: {} }, "/repo", 1000);
  store.update(update("first", details({ startedAt: 1100, uiBadge: "Read-only" })));
  expect(store.runs).toMatchObject([{ startedAt: 1100, readOnly: true }]);
  store.end(end("first"));
  expect(store.runs).toMatchObject([{ status: "ok" }]);

  store.start({ ...start("blind-oracle", "oracle"), args: { task: "Audit plan" } }, "/repo", 1000);
  store.start(
    { ...start("ctx-oracle", "oracle"), args: { task: "Follow up", includeParentSession: true } },
    "/repo",
    1000,
  );
  expect(store.runs.slice(1)).toMatchObject([
    { toolName: "oracle", title: "Audit plan", blind: true },
    { toolName: "oracle", title: "Follow up", blind: false },
  ]);
  store.update({ ...update("ctx-oracle", details({ startedAt: 1200, uiBadge: "Blind" })), toolName: "oracle" });
  expect(store.runs[2]).toMatchObject({ blind: true });
  store.update({ ...update("blind-oracle", details({ startedAt: 1200 })), toolName: "oracle" });
  expect(store.runs[1]).toMatchObject({ blind: false });
});

test("overflow favors live runs, then failures, then cancellations, in launch order", () => {
  const runs = (["ok", "cancelled", "running", "error", "running", "error", "ok", "cancelled"] as const)
    .map((status, index) => run({ status, title: String(index) }));
  const selection = selectVisibleRuns(runs);
  expect(selection.visible.map(({ title }) => title)).toEqual(["1", "2", "3", "4", "5"]);
  expect(selectVisibleRuns(runs, 1)).toMatchObject({ hiddenRunning: 1, hiddenDone: 4, hiddenFailed: 2 });
});

test("live activity uses the latest running tool and summarizes parallel activity", () => {
  const read = call("read", "read", { path: "/repo/config.ts", offset: 3, limit: 4 });
  const codemode = call("code", "codemode", {});
  const grep = call("grep", "grep", { pattern: "setting" }, codemode.id);
  const bash = call("bash", "bash", { command: "ls" });
  expect(formatRunActivity(run(), theme)).toBe("Starting…");
  expect(formatRunActivity(run({ details: details() }), theme)).toBe("Thinking…");
  expect(formatRunActivity(run({ details: details({ activity: "Retrying (1/3)…" }) }), theme)).toBe("Retrying (1/3)…");
  expect(formatRunActivity(run({ details: details({ entries: [read] }) }), theme)).toBe("read config.ts:3-6");
  expect(formatRunActivity(run({ details: details({ entries: [read, codemode, grep] }) }), theme)).toBe("codemode · grep /setting/ (+1)");
  expect(formatRunActivity(run({ details: details({ entries: [bash] }) }), theme)).toContain("bash $ ");
  expect(formatRunActivity(run({ status: "ok", details: details({ toolCount: 4 }) }), theme)).toBe("Done (4 tools)");
  expect(formatRunActivity(run({ status: "error" }), theme)).toBe("Failed");
  expect(formatRunActivity(run({ status: "cancelled" }), theme)).toBe("Cancelled");
});

test("rows fit narrow and wide terminals and keep the marker and elapsed time", () => {
  const item = run({
    toolName: "oracle", readOnly: false,
    details: details({ effectiveModel: "provider/model/variant", parentModel: "provider/default", requestedThinking: "xhigh", effectiveThinking: "high" }),
  });
  expect(renderWidgetRow(item, 80, theme, 3000)).toBe("● oracle · provider/model/variant · high: Review 配置 · Thinking… · 2.0s");
  expect(renderWidgetRow(item, 50, theme, 3000)).toBe("● oracle · high: Review 配置 · Thinking… · 2.0s");
  expect(renderWidgetRow(item, 20, theme, 3000)).not.toContain("model/variant");
  const blindOracle = run({ toolName: "oracle", title: "Audit plan", readOnly: false, blind: true });
  expect(renderWidgetRow(blindOracle, 80, theme, 3000)).toBe("● oracle · ◌: Audit plan · Starting… · 2.0s");
  const resumedSub = run({ toolName: "subagent", title: "Follow up", readOnly: true, resumed: true });
  expect(renderWidgetRow(resumedSub, 80, theme, 3000)).toBe("● subagent · ↻ · ⊖: Follow up · Starting… · 2.0s");
  const ctxOracle = run({ toolName: "oracle", title: "Follow up", readOnly: false, blind: false });
  expect(renderWidgetRow(ctxOracle, 80, theme, 3000)).toBe("● oracle: Follow up · Starting… · 2.0s");
  for (const width of [120, 80, 45, 20]) {
    const line = renderWidgetRow(item, width, theme, 3000);
    expect(visibleWidth(line)).toBeLessThanOrEqual(width);
    expect(line).toMatch(/^● .*2\.0s$/);
  }
  for (const width of [0, 1, 2]) expect(visibleWidth(renderWidgetRow(item, width, theme))).toBeLessThanOrEqual(width);
});

test("a long oracle task leaves room for live activity and fills the remaining row", () => {
  const task = "请独立复审最新版 ".repeat(30).trimEnd();
  const store = new SubagentWidgetStore();
  store.start({ ...start("review", "oracle"), args: { task: `\n${task}\nDo not show this line` } }, "/repo", 1000);
  store.update({ ...update("review", details({ uiBadge: "Blind" })), toolName: "oracle" });
  const [item] = store.runs;
  const wide = renderWidgetRow(item, 600, theme, 3000);
  expect(wide).toBe(`● oracle · ◌: ${task} · Thinking… · 2.0s`);

  const narrow = renderWidgetRow(item, 80, theme, 3000);
  expect(stripTerminalSequences(narrow)).toMatch(/^● oracle · ◌: 请独立复审.*… · Thinking… · 2\.0s$/);
  expect(visibleWidth(narrow)).toBeGreaterThanOrEqual(79);
});

test("widget tool activities adapt to terminal width without fixed-char pre-truncation", () => {
  const bashCmd = `npm run test -- ${"long-suite-name-".repeat(8)}end`;
  expect(bashCmd.length).toBeGreaterThan(140);
  const grepPattern = `pattern_${"segment_".repeat(8)}end`;
  expect(grepPattern.length).toBeGreaterThan(60);
  const findPattern = `**/${"nested-dir/".repeat(6)}*.ts`;
  expect(findPattern.length).toBeGreaterThan(60);
  const codemodeComment = `Inspect ${"detail ".repeat(13)}summary`;
  expect(codemodeComment.length).toBeGreaterThan(90);
  const mcpArgs = { query: `lookup_${"token_".repeat(15)}end` };
  const mcpArgsJson = JSON.stringify(mcpArgs);
  expect(mcpArgsJson.length).toBeGreaterThan(100);

  const withEntry = (entry: ToolCallEntry) => run({ details: details({ entries: [entry] }) });

  const bashRun = withEntry(call("b1", "bash", { command: bashCmd }));
  const bashWide = stripTerminalSequences(renderWidgetRow(bashRun, 240, theme, 3000));
  expect(bashWide).toContain(`bash $ ${bashCmd}`);

  const bashMedium = renderWidgetRow(bashRun, 140, theme, 3000);
  expect(visibleWidth(bashMedium)).toBeGreaterThan(120);
  expect(visibleWidth(bashMedium)).toBeLessThanOrEqual(140);

  for (const width of [80, 45]) {
    const line = renderWidgetRow(bashRun, width, theme, 3000);
    expect(visibleWidth(line)).toBeLessThanOrEqual(width);
    expect(stripTerminalSequences(line)).toMatch(width >= 80 ? /^● .*Review 配置.*bash.*2\.0s$/ : /^● .*Review.*bash.*2\.0s$/);
  }

  expect(stripTerminalSequences(renderWidgetRow(
    withEntry(call("g1", "grep", { pattern: grepPattern })), 240, theme, 3000,
  ))).toContain(`grep /${grepPattern}/`);

  expect(stripTerminalSequences(renderWidgetRow(
    withEntry(call("f1", "find", { pattern: findPattern })), 240, theme, 3000,
  ))).toContain(`find ${findPattern}`);

  expect(stripTerminalSequences(renderWidgetRow(
    withEntry(call("c1", "codemode", { code: `// ${codemodeComment}\nreturn 1;` })), 240, theme, 3000,
  ))).toContain(`codemode ${codemodeComment}`);

  expect(stripTerminalSequences(renderWidgetRow(
    withEntry(call("m1", "custom_mcp", mcpArgs)), 240, theme, 3000,
  ))).toContain(`custom_mcp ${mcpArgsJson}`);

  const truncatedBash = withEntry(call("b2", "bash", { command: `echo ${"x".repeat(90)}${ARGS_TRUNCATED_SUFFIX}` }));
  const truncatedActivity = stripTerminalSequences(formatRunActivity(truncatedBash, theme));
  expect(truncatedActivity).toContain(`echo ${"x".repeat(90)}…`);
  expect(truncatedActivity).not.toContain(ARGS_TRUNCATED_SUFFIX);
});

function harness(settings: unknown = {}, dock = 6) {
  const handlers = new Map<string, (event: unknown, ctx: ExtensionContext) => void>();
  const above = new Container();
  const block = (...lines: string[]) => ({ render: () => lines, invalidate() {} });
  const terminal = { rows: 24 };
  const ui = {
    mode: "fullscreen",
    terminal,
    requestRender: vi.fn(),
    children: [block("transcript"), block(), block("working"), above, block("border", "input", "border"), block(), block("footer")].slice(0, dock + 1),
  };
  let widget: Component | undefined;
  const setWidget = vi.fn((_key: string, factory?: (tui: TUI, theme: Theme) => Component) => {
    widget = factory?.(ui as unknown as TUI, theme);
    above.clear();
    above.addChild(block(""));
    if (widget) above.addChild(widget);
  });
  const ctx = { mode: "tui", cwd: "/repo", sessionManager: {}, ui: { setWidget, notify: vi.fn() } } as unknown as ExtensionContext;
  registerSubagentWidget({
    on: (name: string, handler: (event: unknown, ctx: ExtensionContext) => void) => handlers.set(name, handler),
    getSettings: () => settings,
  } as unknown as ExtensionAPI);
  const emit = (type: string, event?: unknown, context = ctx) => handlers.get(type)?.(event, context);
  emit("session_start");
  return { emit, ctx, setWidget, ui, terminal, rows: () => widget?.render(80) };
}

test("mounts above the editor once per concurrent batch and unmounts at the end of the turn", () => {
  const h = harness();
  h.emit("tool_execution_start", start("one"));
  expect(h.setWidget).toHaveBeenCalledWith(WIDGET_KEY, expect.any(Function), { placement: "aboveEditor" });
  h.emit("tool_execution_start", start("two"));
  h.emit("tool_execution_end", end("one"));
  expect(h.setWidget).toHaveBeenCalledTimes(1);
  expect(h.ui.requestRender).toHaveBeenCalledTimes(2);
  expect(h.rows()).toEqual([expect.stringContaining("Done"), expect.stringContaining("Starting…")]);
  h.emit("tool_execution_end", end("two"));
  expect(h.rows()).toEqual([expect.stringContaining("Done"), expect.stringContaining("Done")]);
  h.emit("turn_end");
  expect(h.setWidget).toHaveBeenLastCalledWith(WIDGET_KEY, undefined);
});

test("a call that fails before running stays visible while later calls in the batch run", () => {
  // Parallel batches emit the end of an immediately rejected call before the next call starts.
  const h = harness();
  h.emit("tool_execution_start", start("blocked"));
  h.emit("tool_execution_end", end("blocked", { content: [{ type: "text", text: "Blocked by hook" }] }, true));
  h.emit("tool_execution_start", start("next"));
  expect(h.setWidget).toHaveBeenCalledTimes(1);
  expect(h.rows()).toEqual([expect.stringContaining("Blocked by hook"), expect.stringContaining("Starting…")]);
});

test("an unrecognized fullscreen layout hides the widget and warns once", async () => {
  const h = harness({}, 5);
  h.emit("tool_execution_start", start("one"));
  expect(h.rows()).toEqual([]);
  expect(h.rows()).toEqual([]);
  await Promise.resolve();
  expect(h.ctx.ui.notify).toHaveBeenCalledTimes(1);
  expect(h.ctx.ui.notify).toHaveBeenCalledWith(expect.stringContaining("unrecognized Pi fullscreen layout"), "warning");
});

test("the widget follows the configuration loaded at session start", () => {
  const settings = { subagent: { widget: false } };
  const h = harness(settings);
  h.emit("tool_execution_start", start("one"));
  h.emit("tool_execution_update", update("one", details()));
  h.emit("tool_execution_end", end("one"));
  expect(h.setWidget).not.toHaveBeenCalled();

  settings.subagent.widget = true;
  h.emit("session_start");
  h.emit("tool_execution_start", start("two"));
  h.emit("tool_execution_update", update("two", details({ startedAt: Date.now() })));
  expect(h.rows()).toEqual([expect.stringContaining("subagent · ⊖ · provider/model: Review two · Thinking…")]);
});

test("height limits reserve the existing dock and a transcript row, with no rows in regular mode", () => {
  const h = harness();
  for (let index = 0; index < 7; index++) h.emit("tool_execution_start", start(String(index)));
  expect(h.rows()).toHaveLength(6);
  expect(h.rows()?.at(-1)).toBe("… +2 more (2 running)");
  h.terminal.rows = 9;
  expect(h.rows()).toHaveLength(2);
  expect(h.rows()?.at(-1)).toBe("… +6 more (6 running)");
  h.terminal.rows = 8;
  expect(h.rows()).toHaveLength(1);
  h.terminal.rows = 7;
  expect(h.rows()).toEqual([]);
  h.terminal.rows = 24;
  h.ui.mode = "regular";
  expect(h.rows()).toEqual([]);
  h.ui.mode = "fullscreen";
  expect(h.rows()).toHaveLength(6);
});

test.each(["turn_end", "agent_end", "agent_settled", "session_shutdown", "session_start"])("%s clears the current batch", (event) => {
  const h = harness();
  h.emit("tool_execution_start", start("one"));
  h.emit(event);
  expect(h.rows()).toBeUndefined();
  h.emit("tool_execution_update", update("one", details()));
  expect(h.rows()).toBeUndefined();
});

test("other sessions and non-TUI modes do not change the widget", () => {
  const h = harness({ subagent: { widget: null } });
  expect(h.ctx.ui.notify).toHaveBeenCalledWith(expect.stringContaining("subagent.widget"), "warning");
  for (const context of [{ ...h.ctx, mode: "print" }, { ...h.ctx, mode: "rpc" }, { ...h.ctx, sessionManager: {} }] as ExtensionContext[]) {
    h.emit("tool_execution_start", start("other"), context);
  }
  expect(h.setWidget).not.toHaveBeenCalled();
  h.emit("tool_execution_start", start("one"));
  h.emit("agent_end", undefined, { ...h.ctx, sessionManager: {} } as ExtensionContext);
  expect(h.rows()?.[0]).toContain("Review one");
});

const savedNoColor = process.env.NO_COLOR;

afterEach(() => {
  vi.useRealTimers();
  if (savedNoColor === undefined) delete process.env.NO_COLOR;
  else process.env.NO_COLOR = savedNoColor;
});

test("widget shimmers running status words on a real theme, preserves narrow widths, and keeps tool/finished rows static", () => {
  delete process.env.NO_COLOR;
  const realTheme = createRealTheme("dark");
  const thinkingRun = run({ details: details({ activity: "Thinking" }) });
  const frame1 = renderWidgetRow(thinkingRun, 80, realTheme, 400);
  const frame2 = renderWidgetRow(thinkingRun, 80, realTheme, 640);
  expect(stripTerminalSequences(frame1)).toContain("Thinking…");
  expect(stripTerminalSequences(frame1)).toBe(stripTerminalSequences(frame2));
  expect(frame1).not.toBe(frame2);
  for (const activity of ["Starting…", "Running 1 tool…", "Retrying (1/3)…"]) {
    const item = run({ details: details({ activity }) });
    expect(formatRunActivity(item, realTheme, 400)).toBe(activity);
    expect(formatRunActivity(item, realTheme, 640)).toBe(activity);
  }

  for (const width of [120, 80, 45, 20]) {
    const line = renderWidgetRow(thinkingRun, width, realTheme, 500);
    expect(visibleWidth(line)).toBeLessThanOrEqual(width);
  }

  // Running concrete tool call stays static.
  const toolRun = run({ details: details({ entries: [call("r1", "read", { path: "/repo/a.ts" })] }) });
  expect(formatRunActivity(toolRun, realTheme, 400)).toBe(formatRunActivity(toolRun, realTheme, 640));

  // Finished rows stay static.
  const doneRun = run({ status: "ok", durationMs: 1200, details: details({ toolCount: 2 }) });
  expect(renderWidgetRow(doneRun, 80, realTheme, 400)).toBe(renderWidgetRow(doneRun, 80, realTheme, 640));

  // NO_COLOR falls back to plain unstyled text matching other activity labels.
  process.env.NO_COLOR = "1";
  expect(formatRunActivity(thinkingRun, realTheme, 400)).toBe("Thinking…");
  expect(formatRunActivity(thinkingRun, realTheme, 640)).toBe("Thinking…");
});

test("widget shimmer clock ticks only while thinking, stops when leaving thinking or finishing, and respects NO_COLOR", () => {
  vi.useFakeTimers();
  delete process.env.NO_COLOR;
  const h = harness();
  // Starting… does not start the shimmer clock.
  h.emit("tool_execution_start", start("one"));
  h.ui.requestRender.mockClear();
  vi.advanceTimersByTime(SHIMMER_FRAME_MS * 3);
  expect(h.ui.requestRender).not.toHaveBeenCalled();

  // Entering Thinking starts the 80ms clock.
  h.emit("tool_execution_update", update("one", details({ activity: "Thinking" })));
  h.ui.requestRender.mockClear();
  vi.advanceTimersByTime(SHIMMER_FRAME_MS * 3);
  expect(h.ui.requestRender).toHaveBeenCalledTimes(3);

  // Switching to Writing… stops the clock immediately.
  h.emit("tool_execution_update", update("one", details({ activity: "Writing…" })));
  h.ui.requestRender.mockClear();
  vi.advanceTimersByTime(SHIMMER_FRAME_MS * 3);
  expect(h.ui.requestRender).not.toHaveBeenCalled();

  // Re-entering Thinking and ending the run stops the clock even before turn_end.
  h.emit("tool_execution_update", update("one", details({ activity: "Thinking" })));
  h.emit("tool_execution_end", end("one"));
  h.ui.requestRender.mockClear();
  vi.advanceTimersByTime(SHIMMER_FRAME_MS * 3);
  expect(h.ui.requestRender).not.toHaveBeenCalled();
  h.emit("turn_end");

  // NO_COLOR suppresses timer ticks even while thinking.
  process.env.NO_COLOR = "1";
  h.emit("tool_execution_start", start("two"));
  h.emit("tool_execution_update", update("two", details({ activity: "Thinking" })));
  h.ui.requestRender.mockClear();
  vi.advanceTimersByTime(SHIMMER_FRAME_MS * 3);
  expect(h.ui.requestRender).not.toHaveBeenCalled();
});
