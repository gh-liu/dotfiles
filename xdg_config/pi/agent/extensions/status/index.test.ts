import { homedir } from "node:os";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";

import type { ExtensionAPI, ExtensionContext, SessionEntry, Theme } from "@earendil-works/pi-coding-agent";
import type { Usage } from "@earendil-works/pi-ai";
import { stripTerminalSequences, visibleWidth } from "@earendil-works/pi-tui";

import status, { formatDirectory } from "./index.ts";

type Handler = (event: any, context: ExtensionContext) => void | Promise<void>;

const disposers: Array<() => void> = [];

afterEach(() => {
  for (const dispose of disposers.splice(0)) dispose();
  vi.restoreAllMocks();
  vi.unstubAllEnvs();
});

function createMockTheme(): Theme {
  return {
    bold: (text: string) => text,
    // ANSI styles occupy no columns, unlike visible markup in a theme mock.
    fg: (_color: string, text: string) => `\u001b[37m${text}\u001b[39m`,
    getThinkingBorderColor: (level: string) => (text: string) =>
      `\u001b[${level === "high" ? 35 : 36}m${text}\u001b[39m`,
  } as unknown as Theme;
}

function setup(options: {
  idle?: boolean;
  oauth?: boolean;
  provider?: string;
  model?: { provider: string; id: string; contextWindow: number } | undefined;
  subscriptionAuth?: boolean;
  thinking?: "minimal" | "low" | "medium" | "high" | "xhigh" | "max";
  cwd?: string;
  branch?: string | null;
  sessionName?: string;
  entries?: SessionEntry[];
  contextUsage?: { percent: number | null; contextWindow: number; tokens: number | null };
  borderColor?: (text: string) => string;
  uiTheme?: Theme | undefined;
} = {}) {
  let autoCompact = true;
  let entries = options.entries ?? [];
  let contextUsage = options.contextUsage ?? { percent: 12.5, contextWindow: 100_000, tokens: 12_500 };
  const handlers = new Map<string, Handler>();
  let footerFactory: ((tui: any, theme: Theme, footerData: any) => any) | undefined;
  let editorFactory: ((tui: any, theme: any, keybindings: any) => any) | undefined;
  let idle = options.idle ?? true;
  let sessionName = options.sessionName;
  let thinking = options.thinking;
  const setWorkingVisible = vi.fn();
  const setFooter = vi.fn((factory: typeof footerFactory) => { footerFactory = factory ?? undefined; });
  const setEditorComponent = vi.fn((factory: typeof editorFactory) => { editorFactory = factory ?? undefined; });
  const getSettings = vi.fn(() => ({ compaction: { enabled: autoCompact } }));
  const unsubscribeBranch = vi.fn();
  const theme = "uiTheme" in options ? options.uiTheme : createMockTheme();
  let model = "model" in options
    ? options.model
    : {
      provider: options.provider ?? "example",
      id: "model",
      contextWindow: 100_000,
    };
  const sessionManager = {
    getEntries: () => entries,
  };
  const context = {
    cwd: options.cwd ?? process.cwd(),
    mode: "tui",
    get model() {
      return model;
    },
    sessionManager,
    modelRegistry: {
      getProvider: () => ({ auth: { oauth: options.subscriptionAuth ? { isSubscription: true } : undefined } }),
      isUsingOAuth: () => options.oauth ?? false,
    },
    getContextUsage: () => contextUsage,
    isIdle: () => idle,
    isProjectTrusted: () => true,
    ui: {
      theme,
      setFooter,
      setEditorComponent,
      setWorkingVisible,
    },
  } as unknown as ExtensionContext;
  const pi = {
    getThinkingLevel: () => thinking,
    getSessionName: () => sessionName,
    getSettings,
    on: (event: string, handler: Handler) => { handlers.set(event, handler); },
  } as unknown as ExtensionAPI;

  status(pi);
  handlers.get("session_start")?.({ type: "session_start" }, context);
  if (!footerFactory) throw new Error("Status extension did not register a footer");
  if (!editorFactory) throw new Error("Status extension did not register an editor");

  const editor = editorFactory(
    { requestRender: vi.fn(), terminal: { rows: 24 } },
    {
      borderColor: options.borderColor ?? ((text: string) => text),
      selectList: {
        selectedPrefix: (text: string) => text,
        selectedText: (text: string) => text,
        description: (text: string) => text,
        scrollInfo: (text: string) => text,
        noMatch: (text: string) => text,
      },
    },
    { matches: () => false },
  );
  const editorRaw = (width = 160): string => editor.render(width).join("\n");
  const editorRender = (width = 160) => stripTerminalSequences(editorRaw(width));

  const requestRender = vi.fn();
  const component = footerFactory(
    { requestRender },
    theme ?? createMockTheme(),
    {
      getGitBranch: () => options.branch ?? null,
      onBranchChange: () => unsubscribeBranch,
    },
  );
  disposers.push(() => {
    component.dispose?.();
    handlers.get("session_shutdown")?.({ type: "session_shutdown" }, context);
  });

  const renderRaw = (width = 160) => component.render(width)[0];
  const render = (width = 160) => stripTerminalSequences(renderRaw(width));
  const fire = async (event: string, payload: Record<string, unknown> = {}, overrideCtx = context) => {
    await handlers.get(event)?.({ type: event, ...payload }, overrideCtx);
  };
  return {
    context,
    handlers,
    fire,
    render,
    renderRaw,
    editor,
    editorRender,
    editorRaw,
    component,
    requestRender,
    setWorkingVisible,
    setFooter,
    setEditorComponent,
    getSettings,
    unsubscribeBranch,
    setIdle: (next: boolean) => { idle = next; },
    setSessionName: (next: string | undefined) => { sessionName = next; },
    setThinking: (next: typeof thinking) => { thinking = next; },
    setModel: (next: typeof model) => { model = next; },
    setEntries: (next: SessionEntry[]) => { entries = next; },
    setContextUsage: (next: typeof contextUsage) => { contextUsage = next; },
    setAutoCompact: (next: boolean) => { autoCompact = next; },
  };
}

function usage(input: number, output: number, cost: number, cacheRead = 0, cacheWrite = 0): Usage {
  return {
    input,
    output,
    cacheRead,
    cacheWrite,
    totalTokens: input + output + cacheRead + cacheWrite,
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: cost },
  };
}

function assistantEntry(value: Usage): SessionEntry {
  return {
    type: "message",
    id: "assistant",
    parentId: null,
    timestamp: "2026-01-01T00:00:00.000Z",
    message: {
      role: "assistant",
      content: [],
      api: "anthropic-messages",
      provider: "example",
      model: "model",
      usage: value,
      stopReason: "stop",
      timestamp: 0,
    },
  };
}

test("re-exports formatDirectory from the extension entrypoint", () => {
  expect(formatDirectory(`${homedir()}/project`, 32)).toBe("~/project");
});

describe.each([undefined, "1"])("status extension integration (NO_COLOR=%s)", (noColor) => {
  beforeEach(() => vi.stubEnv("NO_COLOR", noColor));

  test("renders editor metadata, footer metrics, directory, branch, and session rename lifecycle", async () => {
    const env = setup({
      cwd: `${homedir()}/project`,
      branch: "main",
      provider: "acme",
      thinking: "high",
      sessionName: "Fix bookmarks",
      entries: [assistantEntry(usage(20, 2, 0.002, 60, 20))],
    });

    const footer = env.render(300);
    expect(footer).toContain(" ● READY  · ~/project · main · Fix bookmarks");
    expect(footer).toContain("in 20");
    expect(footer).toContain("out 2");
    expect(footer).toContain("cache 60%");
    expect(footer).toContain("$0.002");
    expect(footer).toContain("ctx 12.5%/100k (auto)");
    expect(footer).not.toContain("acme");

    const editorLines = env.editorRaw().split("\n");
    expect(stripTerminalSequences(editorLines[0])).toContain("high • model(acme)");
    expect(editorLines[0]).toContain("\u001b[35mhigh\u001b[39m");
    expect(editorLines.at(-1)).toBe(`\u001b[35m${"─".repeat(160)}\u001b[39m`);

    env.setSessionName("Review status");
    await env.fire("session_info_changed", { name: "Review status" });
    expect(env.render(300)).toContain("main · Review status");

    env.setSessionName(undefined);
    await env.fire("session_info_changed", { name: undefined });
    expect(env.render(300)).not.toContain("Review status");
  });

  test("reflects live pi.getSettings() autoCompact changes on next render without events", () => {
    const env = setup();
    expect(env.render(300)).toContain("(auto)");
    env.setAutoCompact(false);
    expect(env.render(300)).not.toContain("(auto)");
    env.setAutoCompact(true);
    expect(env.render(300)).toContain("(auto)");
  });

  test("preserves editor border styling independently after footer dispose and does not call getSettings during editor render", () => {
    const themed = setup({ thinking: "high" });
    themed.getSettings.mockClear();
    expect(themed.editorRaw().split("\n").at(-1)).toBe(`\u001b[35m${"─".repeat(160)}\u001b[39m`);
    expect(themed.getSettings).not.toHaveBeenCalled();

    themed.component.dispose?.();
    expect(themed.editorRaw().split("\n").at(-1)).toBe(`\u001b[35m${"─".repeat(160)}\u001b[39m`);

    const unthemed = setup({
      uiTheme: undefined,
      thinking: undefined,
      model: undefined,
      borderColor: (text: string) => `[${text}]`,
    });
    const lines = unthemed.editor.render(20);
    expect(lines[0]).toBe(`[${"─".repeat(20)}]`);
    expect(lines.at(-1)).toBe(`[${"─".repeat(20)}]`);
    expect(lines[0]).not.toContain("[[");
  });

  test("preserves autocomplete dropdown rows and scroll indicators in CustomEditor", async () => {
    const env = setup({ thinking: "high" });
    env.editor.setAutocompleteProvider({
      getSuggestions: async () => ({
        items: [
          { value: "help", label: "help" },
          { value: "quit", label: "quit" },
        ],
        prefix: "/",
      }),
      applyCompletion: (lines: string[], cursorLine: number, cursorCol: number) => ({
        lines,
        cursorLine,
        cursorCol,
      }),
    });
    env.editor.handleInput("/");
    await new Promise((resolve) => setTimeout(resolve, 20));

    const rawLines = env.editor.render(80);
    const plainLines = rawLines.map((line: string) => stripTerminalSequences(line));
    expect(plainLines.some((line: string) => line.includes("help"))).toBe(true);
    expect(plainLines.some((line: string) => line.includes("quit"))).toBe(true);
    const quitIndex = plainLines.findIndex((line: string) => line.includes("quit"));
    expect(rawLines[quitIndex - 2]).toBe(`\u001b[35m${"─".repeat(80)}\u001b[39m`);

    env.editor.setText(Array.from({ length: 14 }, (_, i) => `line ${i + 1}`).join("\n"));
    for (let i = 0; i < 6; i++) env.editor.handleInput("\u001b[A");
    const scrolledLines = env.editor.render(80).map((line: string) => stripTerminalSequences(line));
    expect(scrolledLines[0]).toContain("↑");
    expect(scrolledLines[0]).toContain("high • model(example)");
    expect(scrolledLines.at(-1)).toContain("↓");
    expect(env.editorRaw(12).split("\n").every((line) => visibleWidth(line) <= 12)).toBe(true);
  });

  test("keeps READY when a nested tool finishes after an aborted run settles", async () => {
    const env = setup({ idle: false });
    const script = { toolCallId: "script", toolName: "codemode" };
    const child = { toolCallId: "script/1", parentToolCallId: "script", toolName: "bash" };
    await env.fire("agent_start");
    await env.fire("tool_execution_start", script);
    await env.fire("tool_execution_start", child);
    expect(env.render()).toContain("RUNNING TOOLS");
    await env.fire("tool_execution_end", { ...script, isError: true });
    env.setIdle(true);
    await env.fire("agent_settled", { aborted: true });
    expect(env.render()).toContain("READY");
    await env.fire("tool_execution_end", { ...child, isError: true });
    expect(env.render()).toContain("READY");
  });

  test("wires activity transitions, session_tree refresh, subscription badge, and shutdown restoration", async () => {
    const env = setup({ provider: "kimi-coding", entries: [assistantEntry(usage(10, 5, 0.001, 90))] });
    expect(env.render(300)).toContain("(sub)");

    env.setIdle(false);
    await env.fire("before_agent_start");
    expect(env.render()).toContain("WAITING");
    await env.fire("tool_execution_start", { toolCallId: "tool-1" });
    expect(env.render()).toContain("RUNNING TOOLS");
    await env.fire("ui_prompt_start", { kind: "confirm", reason: "ui_prompt" });
    expect(env.render()).toContain("INPUT NEEDED");
    await env.fire("ui_prompt_end", { kind: "confirm", reason: "ui_prompt" });
    expect(env.render()).toContain("RUNNING TOOLS");

    await env.fire("message_end", { message: { role: "assistant", stopReason: "error" } });
    env.setIdle(true);
    await env.fire("agent_settled");
    expect(env.render()).toContain("ERROR");

    env.setEntries([assistantEntry(usage(200, 40, 0.05, 800))]);
    env.setContextUsage({ percent: 45.0, contextWindow: 100_000, tokens: 45_000 });
    await env.fire("session_tree");
    const afterTree = env.render(300);
    expect(afterTree).toContain("READY");
    expect(afterTree).toContain("ctx 45.0%/100k");
    expect(afterTree).toContain("in 200");
    expect(afterTree).toContain("$0.050");

    await env.fire("session_shutdown");
    expect(env.setWorkingVisible).toHaveBeenCalledWith(true);
    expect(env.setFooter).toHaveBeenLastCalledWith(undefined);
    expect(env.setEditorComponent).toHaveBeenLastCalledWith(undefined);
  });

  test("cycles 4-frame spinners smoothly without skipping frames across timer wrap", async () => {
    vi.useFakeTimers();
    try {
      const env = setup({ idle: false });
      await env.fire("message_update", { assistantMessageEvent: { type: "thinking_start" } });
      const glyphs: string[] = [];
      for (let i = 0; i < 12; i++) {
        const match = env.render(300).match(/([∼≈≋]) THINKING/);
        glyphs.push(match?.[1] ?? "");
        vi.advanceTimersByTime(80);
      }
      expect(glyphs).toEqual(["∼", "≈", "≋", "≈", "∼", "≈", "≋", "≈", "∼", "≈", "≋", "≈"]);
    } finally {
      vi.useRealTimers();
    }
  });
});

test("wires turn_end, model_select, thinking_level_select, and compaction event payloads", async () => {
  const env = setup({ thinking: "low" });
  env.setEntries([assistantEntry(usage(50, 10, 0.012, 50))]);
  await env.fire("turn_end");
  expect(env.render(300)).toContain("in 50");
  expect(env.render(300)).toContain("$0.012");

  env.setModel({ provider: "openai", id: "gpt-5", contextWindow: 200_000 });
  await env.fire("model_select");
  expect(env.editorRender()).toContain("gpt-5(openai)");

  env.setThinking("high");
  await env.fire("thinking_level_select");
  expect(env.editorRender()).toContain("high • gpt-5(openai)");

  // Manual compaction returns to READY even while ctx.isIdle() is still false.
  env.setIdle(false);
  await env.fire("session_before_compact", { reason: "manual", willRetry: false });
  expect(env.render()).toContain("COMPACTING");
  await env.fire("session_compact", { reason: "manual", willRetry: false });
  expect(env.render()).toContain("READY");

  // Compaction failure with aborted=false transitions to ERROR; aborted=true returns to READY when idle.
  await env.fire("session_before_compact", { reason: "manual", willRetry: false });
  await env.fire("session_compact_failed", { reason: "manual", aborted: false, willRetry: false });
  expect(env.render()).toContain("ERROR");

  env.setIdle(true);
  await env.fire("session_before_compact", { reason: "manual", willRetry: false });
  await env.fire("session_compact_failed", { reason: "manual", aborted: true, willRetry: false });
  expect(env.render()).toContain("READY");
});

test("unsubscribes branch listener and stops/suppresses spinner after footer dispose", async () => {
  vi.useFakeTimers();
  try {
    const env = setup({ idle: false });
    expect(vi.getTimerCount()).toBe(1);

    env.component.dispose?.();
    expect(env.unsubscribeBranch).toHaveBeenCalledTimes(1);
    expect(vi.getTimerCount()).toBe(0);

    // Subsequent streaming events while no footer is mounted must not restart an orphan timer.
    await env.fire("message_update", { assistantMessageEvent: { type: "thinking_delta" } });
    expect(vi.getTimerCount()).toBe(0);
  } finally {
    vi.useRealTimers();
  }
});

test("ignores stale session events after switching sessions", async () => {
  const env = setup();
  const staleContext = {
    ...env.context,
    sessionManager: { getEntries: () => [] },
  } as unknown as ExtensionContext;

  await env.fire("before_agent_start", {}, staleContext);
  expect(env.render()).toContain("READY");
});

test("does not scan session entries or read settings in non-TUI mode", async () => {
  const getEntries = vi.fn(() => []);
  const getSettings = vi.fn(() => ({ compaction: { enabled: true } }));
  const handlers = new Map<string, Handler>();
  const context = {
    cwd: process.cwd(),
    mode: "print",
    model: { provider: "example", id: "model", contextWindow: 100_000 },
    sessionManager: { getEntries },
    modelRegistry: { getProvider: () => undefined, isUsingOAuth: () => false },
    getContextUsage: () => ({ percent: 10, contextWindow: 100_000, tokens: 10_000 }),
    isIdle: () => true,
    isProjectTrusted: () => true,
    ui: { setFooter: vi.fn(), setEditorComponent: vi.fn(), setWorkingVisible: vi.fn() },
  } as unknown as ExtensionContext;
  const pi = {
    getThinkingLevel: () => undefined,
    getSessionName: () => undefined,
    getSettings,
    on: (event: string, handler: Handler) => { handlers.set(event, handler); },
  } as unknown as ExtensionAPI;

  status(pi);
  await handlers.get("session_start")?.({ type: "session_start" }, context);
  await handlers.get("turn_end")?.({ type: "turn_end" }, context);
  await handlers.get("agent_settled")?.({ type: "agent_settled" }, context);
  await handlers.get("model_select")?.({ type: "model_select" }, context);
  await handlers.get("thinking_level_select")?.({ type: "thinking_level_select" }, context);
  await handlers.get("session_info_changed")?.({ type: "session_info_changed" }, context);
  await handlers.get("session_tree")?.({ type: "session_tree" }, context);

  expect(getSettings).not.toHaveBeenCalled();
  expect(getEntries).not.toHaveBeenCalled();
});
