import { initTheme, type Theme } from "@earendil-works/pi-coding-agent";
import { hyperlink, resetCapabilitiesCache, setCapabilityOverrides, stripTerminalSequences, visibleWidth } from "@earendil-works/pi-tui";
import { afterEach, beforeAll, expect, test, vi } from "vitest";
import { SessionTelemetry } from "../../infrastructure/telemetry.ts";
import { createRealTheme } from "../../test-helpers.ts";
import type { Details, TimelineEntry, ToolCallEntry } from "../../domain/types.ts";
import { duration, formatTokenUsage, formatToolCall } from "./format.ts";
import { formatJsForDisplay } from "./format-js.ts";
import { configureRoleIcons } from "./role-icons.ts";
import { createRenderCall, renderResult } from "./renderer.ts";

const theme = {
  fg: (_color: string, value: string) => value,
  bold: (value: string) => value,
} as Theme;

beforeAll(() => {
  initTheme("dark", false);
});

afterEach(() => {
  resetCapabilitiesCache();
});

function makeDetails(overrides: Partial<Details> = {}): Details {
  return {
    status: "ok",
    startedAt: 1_000,
    durationMs: 1_200,
    activity: "Complete",
    entries: [],
    omitted: 0,
    running: 0,
    ...overrides,
  };
}

test("duration formats milliseconds, seconds, minutes, and hours", () => {
  expect(duration(0)).toBe("0ms");
  expect(duration(999)).toBe("999ms");
  expect(duration(1_250)).toBe("1.3s");
  expect(duration(59_949)).toBe("59.9s");
  expect(duration(59_950)).toBe("1m 0s");
  expect(duration(3_599_000)).toBe("59m 59s");
  expect(duration(3_600_000)).toBe("1h 0m 0s");
  expect(duration(3_661_000)).toBe("1h 1m 1s");
});

test("createRenderCall shows [invalid arg] for non-string description or task", () => {
  configureRoleIcons({ getSettings: () => ({ subagent: { icon: "◆" } }) } as any);
  const renderCall = createRenderCall("subagent");
  const badTask = renderCall({ task: 123 as unknown as string }, theme, {} as any).render(80).join("\n");
  expect(badTask).toContain("◆ [invalid arg]");

  const badDesc = renderCall({ description: { nested: true } as unknown as string, task: "Inspect" }, theme, {} as any)
    .render(80)
    .join("\n");
  expect(badDesc).toContain("◆ [invalid arg]");
  expect(badDesc).toContain("Inspect");

  const valid = renderCall({ description: "Check", task: "Inspect" }, theme, {} as any).render(80).join("\n");
  expect(valid).not.toContain("[invalid arg]");
  expect(valid).toContain("Check");
});

test("renderResult shows Child session path when expanded and hides it when collapsed for clean runs", () => {
  setCapabilityOverrides({ hyperlinks: false });
  const sessionFile = "/tmp/child-session.jsonl";
  const render = (entries: TimelineEntry[], expanded = true) =>
    renderResult(
      { content: [{ type: "text", text: "Done" }], details: makeDetails({ sessionFile, entries }) },
      { expanded, isPartial: false },
      theme,
      { isError: false } as any,
    )
      .render(100)
      .join("\n");

  const cleanEntries: TimelineEntry[] = [
    { kind: "thinking", id: "t1", text: "Short", status: "ok", startedAt: 1_000, durationMs: 100 },
    { kind: "tool", id: "c1", name: "read", argsJson: '{"path":"a.ts"}', status: "ok", startedAt: 1_100, durationMs: 50 },
  ];
  expect(render(cleanEntries, false)).not.toContain("Session:");
  expect(render(cleanEntries, true)).toContain(`Session: ${sessionFile}`);

  const thinkingEntries: TimelineEntry[] = [
    { kind: "thinking", id: "t1", text: "Long", truncated: true, status: "ok", startedAt: 1_000, durationMs: 100 },
  ];
  expect(render(thinkingEntries, false)).not.toContain("Session:");
  expect(render(thinkingEntries, true)).toContain(`Session: ${sessionFile}`);

  const argsEntries: TimelineEntry[] = [
    { kind: "tool", id: "c1", name: "codemode", argsJson: '{"code":"x"}', argsTruncated: true, status: "ok", startedAt: 1_100, durationMs: 50 },
  ];
  expect(render(argsEntries, false)).not.toContain("Session:");
  expect(render(argsEntries, true)).toContain(`Session: ${sessionFile}`);
});

test("collapsed preview truncates its expand hint to narrow widths and caches by width", () => {
  const longOutput = Array.from({ length: 12 }, (_, i) => `output line ${i + 1}`).join("\n");
  const component = renderResult(
    { content: [{ type: "text", text: longOutput }], details: makeDetails() },
    { expanded: false, isPartial: false },
    theme,
    {} as any,
  );

  const narrow = component.render(24);
  const hintLine = narrow.find((line) => line.startsWith("… ("));
  expect(hintLine).toBeDefined();
  expect(visibleWidth(hintLine!)).toBeLessThanOrEqual(24);

  // Repeated renders at the same width stay identical and survive invalidate().
  expect(component.render(24)).toEqual(narrow);
  component.invalidate();
  expect(component.render(24)).toEqual(narrow);
});

test("renderResult recursively renders >2-level nested calls and guards against parentId cycles", () => {
  setCapabilityOverrides({ hyperlinks: false });
  const entries: ToolCallEntry[] = [
    { kind: "tool", id: "root", name: "codemode", argsJson: '{"code":"a"}', status: "ok", startedAt: 1_000, durationMs: 300 },
    { kind: "tool", id: "mid", parentId: "root", name: "subagent", argsJson: '{"description":"inner"}', status: "ok", startedAt: 1_050, durationMs: 200 },
    { kind: "tool", id: "leaf", parentId: "mid", name: "read", argsJson: '{"path":"/repo/file.ts"}', status: "ok", startedAt: 1_100, durationMs: 50 },
  ];
  const rendered = renderResult(
    { content: [], details: makeDetails({ entries, effectiveCwd: "/repo" }) },
    { expanded: true, isPartial: false },
    theme,
    {} as any,
  )
    .render(100)
    .join("\n");

  expect(rendered).toContain("✓ codemode");
  expect(rendered).toContain("  ✓ subagent");
  expect(rendered).toContain("    ✓ read file.ts");

  // Malformed cycle must terminate cleanly.
  const cyclic: ToolCallEntry[] = [
    { kind: "tool", id: "a", parentId: "b", name: "read", argsJson: '{"path":"a.ts"}', status: "ok", startedAt: 1_000, durationMs: 10 },
    { kind: "tool", id: "b", parentId: "a", name: "read", argsJson: '{"path":"b.ts"}', status: "ok", startedAt: 1_000, durationMs: 10 },
  ];
  const cyclicOut = renderResult(
    { content: [], details: makeDetails({ entries: cyclic }) },
    { expanded: true, isPartial: false },
    theme,
    {} as any,
  ).render(80);
  expect(Array.isArray(cyclicOut)).toBe(true);
});

test("only codemode child summaries truncate to one line without resetting the background", () => {
  const command = `printf '${"测试".repeat(18)}'`;
  const argsJson = JSON.stringify({ command });
  const entries: ToolCallEntry[] = [
    { kind: "tool", id: "direct", name: "bash", argsJson, status: "ok", startedAt: 1_000, durationMs: 41 },
    { kind: "tool", id: "root", name: "codemode", argsJson: '{"code":"a"}', status: "ok", startedAt: 1_000 },
    {
      kind: "tool", id: "long", parentId: "root", name: "bash", argsJson,
      status: "ok", startedAt: 1_000, durationMs: 81,
    },
    {
      kind: "tool", id: "short", parentId: "root", name: "bash", argsJson: '{"command":"pwd"}',
      status: "ok", startedAt: 1_000, durationMs: 2,
    },
  ];
  const component = renderResult(
    { content: [], details: makeDetails({ entries }) },
    { expanded: true, isPartial: false },
    createRealTheme(),
    {} as any,
  );
  const styled = component.render(36);
  const narrow = styled.map(stripTerminalSequences);
  const directIndex = narrow.findIndex((line) => line.startsWith("✓ bash $ printf"));
  const codemodeIndex = narrow.findIndex((line) => line.startsWith("✓ codemode"));
  expect(codemodeIndex - directIndex).toBeGreaterThan(1);
  expect(narrow[codemodeIndex - 1]).toMatch(/41ms\s*$/);

  const index = narrow.findIndex((line) => line.startsWith("  ✓ bash $ printf"));
  expect(narrow[index]).toMatch(/\.\.\. 81ms$/);
  expect(visibleWidth(narrow[index])).toBeLessThanOrEqual(36);
  expect(styled[index]).not.toContain("\x1b[0m");
  expect(narrow[index + 1]).toBe("  ✓ bash $ pwd 2ms");
  expect(component.render(120).map(stripTerminalSequences)).toContain(`  ✓ bash $ ${command} 81ms`);
});

test("collapsed running codemode child summaries adapt to wide widths while top-level bash stays clipped at 80 chars", () => {
  const command = `echo ${"segment-".repeat(12)}end`;
  expect(command.length).toBeGreaterThan(100);
  const argsJson = JSON.stringify({ command });
  const entries: ToolCallEntry[] = [
    { kind: "tool", id: "direct", name: "bash", argsJson, status: "running", startedAt: 1_000 },
    { kind: "tool", id: "root", name: "codemode", argsJson: '{"code":"a"}', status: "running", startedAt: 1_000 },
    { kind: "tool", id: "child", parentId: "root", name: "bash", argsJson, status: "running", startedAt: 1_000 },
  ];
  const component = renderResult(
    { content: [], details: makeDetails({ status: "running", entries }) },
    { expanded: false, isPartial: true },
    createRealTheme(),
    {} as any,
  );
  const wide = component.render(180).map(stripTerminalSequences);
  expect(wide).not.toContain(`… bash $ ${command}`);
  expect(wide.some((line) => line.startsWith(`… bash $ ${command.slice(0, 79)}…`))).toBe(true);
  expect(wide).toContain(`  … bash $ ${command}`);

  const narrow = component.render(60).map(stripTerminalSequences);
  const childNarrow = narrow.find((line) => line.startsWith("  … bash $ "));
  expect(childNarrow).toMatch(/\.\.\.$/);
  expect(visibleWidth(childNarrow!)).toBeLessThanOrEqual(60);
});

test("OSC 8 hyperlinks are emitted in renderer when supported, and omitted by default in formatToolCall", () => {
  setCapabilityOverrides({ hyperlinks: true });
  const readEntry: ToolCallEntry = {
    kind: "tool",
    id: "r1",
    name: "read",
    argsJson: JSON.stringify({ path: "src/app.ts", offset: 2, limit: 3 }),
    status: "ok",
    startedAt: 1_000,
    durationMs: 10,
  };

  // Widget path (default linkPaths = false) stays plain text.
  expect(formatToolCall(readEntry, theme, false, "/repo")).toBe("read src/app.ts:2-4");

  // Renderer path emits OSC 8 hyperlinks for tool paths and Child session path.
  const rendered = renderResult(
    {
      content: [{ type: "text", text: "ok" }],
      details: makeDetails({
        entries: [{ ...readEntry, argsTruncated: true }],
        effectiveCwd: "/repo",
        sessionFile: "/tmp/session.jsonl",
      }),
    },
    { expanded: true, isPartial: false },
    theme,
    {} as any,
  )
    .render(120)
    .join("\n");

  expect(rendered).toContain(`${hyperlink("src/app.ts", "file:///repo/src/app.ts")}:2-4`);
  expect(rendered).toContain(hyperlink("/tmp/session.jsonl", "file:///tmp/session.jsonl"));

  const oracleSessionFile = "/Users/me/.pi/agent/sessions/oracle/2026-12-24T02-06-11-531Z_01a2a5cc-7c4a-7601-a507-3821ca42405f.jsonl";
  const oracleRendered = renderResult(
    {
      content: [{ type: "text", text: "ok" }],
      details: makeDetails({
        entries: [{ ...readEntry, argsTruncated: true }],
        effectiveCwd: "/repo",
        sessionFile: oracleSessionFile,
      }),
    },
    { expanded: true, isPartial: false },
    theme,
    {} as any,
  )
    .render(160)
    .join("\n");

  expect(oracleRendered).toContain(
    `Session: ${hyperlink("01a2a5cc-7c4a-7601-a507-3821ca42405f.jsonl", `file://${oracleSessionFile}`)}`,
  );
});

test("ThinkingEntry renders reasoning tokens in collapsed and expanded views and omits absent/zero values", () => {
  const entries: TimelineEntry[] = [
    { kind: "thinking", id: "t1", text: "Plan", status: "ok", startedAt: 1_000, durationMs: 5_600, tokens: 1_200 },
    { kind: "thinking", id: "t2", text: "No dur", status: "ok", startedAt: 2_000, tokens: 320 },
    { kind: "thinking", id: "t3", text: "Zero", status: "ok", startedAt: 3_000, durationMs: 400, tokens: 0 },
    { kind: "thinking", id: "t4", text: "Legacy", status: "ok", startedAt: 4_000, durationMs: 800 },
  ];
  const render = (expanded: boolean) =>
    renderResult(
      { content: [{ type: "text", text: "Done" }], details: makeDetails({ entries }) },
      { expanded, isPartial: false },
      theme,
      {} as any,
    )
      .render(100)
      .join("\n");

  for (const expanded of [false, true]) {
    const out = render(expanded);
    expect(out).toContain("✓ Thought (1.2k tok) 5.6s");
    expect(out).toContain("✓ Thought (320 tok)");
    expect(out).toContain("✓ Thought 400ms");
    expect(out).not.toContain("(0 tok)");
    expect(out).toContain("✓ Thought 800ms");
  }
});

test("formatTokenUsage embeds total reasoning tokens under output in expanded footer", () => {
  const baseCost = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 };
  expect(
    formatTokenUsage(
      { input: 12_000, output: 5_100, cacheRead: 8_000, cacheWrite: 0, reasoning: 2_400, totalTokens: 25_100, cost: baseCost },
      theme,
    ),
  ).toEqual(["↑12k ↓5.1k (2.4k thinking)", "8.0k cached"]);

  expect(
    formatTokenUsage(
      { input: 1_500, output: 320, cacheRead: 0, cacheWrite: 0, reasoning: 0, totalTokens: 1_820, cost: baseCost },
      theme,
    ),
  ).toEqual(["↑1.5k ↓320"]);

  expect(
    formatTokenUsage(
      { input: 1_000, output: 0, cacheRead: 0, cacheWrite: 0, reasoning: 500, totalTokens: 1_500, cost: baseCost },
      theme,
    ),
  ).toEqual(["↑1.0k 500 thinking"]);
});

test("SessionTelemetry merges consecutive thinking blocks, attaches reasoning tokens 1:1, and skips ambiguous or textless turns", () => {
  const telemetry = new SessionTelemetry({
    startedAt: 1_000,
    writeBoundary: "strict-readonly",
    parentCwd: "/repo",
  });
  const fakeSession = { sessionManager: { getEntries: () => [] } } as any;
  const fakeManager = { getSessionFile: () => undefined } as any;
  const emit = (event: any) => telemetry.handleEvent(event, fakeSession, fakeManager, () => false, () => {});
  const assistantMsg = (reasoning?: number, stopReason = "toolUse") => ({
    role: "assistant",
    content: [],
    stopReason,
    usage: {
      input: 100,
      output: 1_000,
      cacheRead: 0,
      cacheWrite: 0,
      ...(reasoning !== undefined ? { reasoning } : {}),
      totalTokens: 1_100,
      cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 },
    },
  });

  // 1. Consecutive thinking blocks merge into one entry with 1:1 reasoning tokens.
  emit({ type: "message_start", message: assistantMsg() });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_start", contentIndex: 0 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_delta", contentIndex: 0, delta: "**Step 1**" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_end", contentIndex: 0 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_start", contentIndex: 1 } });
  expect(telemetry.snapshot().entries[0]?.status).toBe("running");
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_delta", contentIndex: 1, delta: "**Step 2**\n\n" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_end", contentIndex: 1 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_start", contentIndex: 2 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_delta", contentIndex: 2, delta: "**Step 3**" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_end", contentIndex: 2 } });
  emit({ type: "message_end", message: assistantMsg(804, "toolUse") });

  const afterTurn1 = telemetry.snapshot().entries;
  expect(afterTurn1).toHaveLength(1);
  expect(afterTurn1[0]).toMatchObject({
    kind: "thinking",
    text: "**Step 1**\n\n**Step 2**\n\n**Step 3**",
    status: "ok",
    tokens: 804,
  });

  // 2. Textless reasoning turn does not synthesize an empty ThinkingEntry.
  emit({ type: "message_start", message: assistantMsg() });
  emit({ type: "message_update", assistantMessageEvent: { type: "text_start", contentIndex: 0 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "text_delta", contentIndex: 0, delta: "Answer" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "text_end", contentIndex: 0 } });
  emit({ type: "message_end", message: assistantMsg(328, "stop") });
  expect(telemetry.snapshot().entries).toHaveLength(1);

  // 3. Non-adjacent thinking blocks stay separate and omit ambiguous per-block tokens.
  emit({ type: "message_start", message: assistantMsg() });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_start", contentIndex: 0 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_delta", contentIndex: 0, delta: "Before text" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_end", contentIndex: 0 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "text_start", contentIndex: 1 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "text_delta", contentIndex: 1, delta: "Middle" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "text_end", contentIndex: 1 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_start", contentIndex: 2 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_delta", contentIndex: 2, delta: "After text" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_end", contentIndex: 2 } });
  emit({ type: "message_end", message: assistantMsg(512, "stop") });

  const afterTurn3 = telemetry.snapshot().entries;
  expect(afterTurn3).toHaveLength(3);
  expect(afterTurn3[1]).toMatchObject({ kind: "thinking", text: "Before text", status: "ok" });
  expect(afterTurn3[2]).toMatchObject({ kind: "thinking", text: "After text", status: "ok" });
  expect(afterTurn3[1].kind === "thinking" && afterTurn3[1].tokens).toBeUndefined();
  expect(afterTurn3[2].kind === "thinking" && afterTurn3[2].tokens).toBeUndefined();

  // 4. Zero/absent reasoning tokens leave entry.tokens undefined.
  emit({ type: "message_start", message: assistantMsg() });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_start", contentIndex: 0 } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_delta", contentIndex: 0, delta: "No count" } });
  emit({ type: "message_update", assistantMessageEvent: { type: "thinking_end", contentIndex: 0 } });
  emit({ type: "message_end", message: assistantMsg(0, "stop") });

  const afterTurn4 = telemetry.snapshot().entries;
  expect(afterTurn4).toHaveLength(4);
  expect(afterTurn4[3].kind === "thinking" && afterTurn4[3].tokens).toBeUndefined();
});

test("paired renderCall and renderResult move badge, model, and thinking to the header line without footer duplication", () => {
  const oracleCall = createRenderCall("oracle");
  const colorSpy = {
    fg: (color: string, value: string) => `<${color}>${value}</${color}>`,
    bold: (value: string) => value,
  } as Theme;
  const state: Record<string, unknown> = {};
  const args = { task: "Review design" };
  const details = makeDetails({
    toolCount: 69,
    durationMs: 131_000,
    uiBadge: "Blind",
    parentModel: "anthropic/claude-opus",
    effectiveModel: "openai-codex/gpt-6.2-astra",
    requestedThinking: "xhigh",
    effectiveThinking: "xhigh",
    usage: {
      input: 12_000,
      output: 5_100,
      cacheRead: 8_000,
      cacheWrite: 0,
      reasoning: 2_400,
      totalTokens: 25_100,
      cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 1.01 },
    },
  });

  // Frame 0 (before renderResult): oracle immediately shows Blind from args.
  const preCall = oracleCall(args, theme, { expanded: false, state: {} } as any).render(100).join("\n");
  expect(preCall.split("\n")[0].trimEnd()).toBe("oracle · ◌");

  // TUI lifecycle: renderCall runs, then renderResult updates headerText before either renders.
  for (const expanded of [false, true]) {
    const callComp = oracleCall(args, colorSpy, { expanded, state } as any);
    const resultComp = renderResult(
      { content: [{ type: "text", text: "Done" }], details },
      { expanded, isPartial: false },
      colorSpy,
      { args, state, isError: false } as any,
    );
    const callOut = callComp.render(240).join("\n");
    const resultOut = resultComp.render(240).join("\n");

    expect(callOut.split("\n")[0].trimEnd()).toBe(
      "<toolTitle>oracle</toolTitle><dim> · </dim><muted>◌</muted><dim> · </dim><accent>openai-codex/gpt-6.2-astra</accent><dim> · </dim><thinkingXhigh>xhigh</thinkingXhigh>",
    );
    expect(resultOut).not.toContain("◌");
    expect(resultOut).not.toContain("openai-codex/gpt-6.2-astra");
    expect(resultOut).not.toContain("xhigh");
    expect(resultOut).toContain("<dim>Took 2m 11s</dim><dim> · </dim><muted>69 tools</muted><dim> · </dim><text>$1.01</text>");
    if (expanded) {
      expect(resultOut).toContain("↑12k ↓5.1k (2.4k thinking)");
    }
  }

  // Clamped thinking renders requested → effective, and same-as-parent model is omitted.
  const subagentCall = createRenderCall("subagent");
  const subState: Record<string, unknown> = {};
  const subArgs = { description: "Explore", task: "Read files", readOnly: true };
  const subCallComp = subagentCall(subArgs, theme, { expanded: false, state: subState } as any);
  const subResultComp = renderResult(
    {
      content: [{ type: "text", text: "ok" }],
      details: makeDetails({
        uiBadge: "Read-only",
        parentModel: "fixture/test",
        effectiveModel: "fixture/test",
        requestedThinking: "off",
        effectiveThinking: "low",
      }),
    },
    { expanded: false, isPartial: false },
    theme,
    { args: subArgs, state: subState, isError: false } as any,
  );
  expect(subCallComp.render(100)[0].trimEnd()).toBe("◆ · ⊖ · fixture/test · off → low");
  const subFooter = subResultComp.render(100).join("\n");
  expect(subFooter).not.toContain("⊖");
  expect(subFooter).not.toContain("off → low");

  // Resumed subagent shows ↻ + short ID + turn in header before renderResult and avoids duplicating in footer.
  const resumedState: Record<string, unknown> = {};
  const resumedArgs = { description: "Continue", task: "More work", resume: "sess-123456", readOnly: true };
  expect(subagentCall(resumedArgs, theme, { expanded: false, state: {} } as any).render(100)[0].trimEnd()).toBe("◆ · ↻ sess-1 · ⊖");
  const resumedCallComp = subagentCall(resumedArgs, theme, { expanded: false, state: resumedState } as any);
  const resumedResultComp = renderResult(
    {
      content: [{ type: "text", text: "ok" }],
      details: makeDetails({
        resumed: true,
        sessionId: "sess-123456",
        turnNumber: 2,
        resumedFromStatus: "cancelled",
        uiBadge: "Read-only",
        effectiveModel: "fixture/test",
        effectiveThinking: "high",
        usage: { input: 50, output: 10, cacheRead: 0, cacheWrite: 0, totalTokens: 60, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0.01 } },
        cumulativeUsage: { input: 150, output: 30, cacheRead: 0, cacheWrite: 0, totalTokens: 180, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0.03 } },
      }),
    },
    { expanded: true, isPartial: false },
    theme,
    { args: resumedArgs, state: resumedState, isError: false } as any,
  );
  expect(resumedCallComp.render(120)[0].trimEnd()).toBe("◆ · ↻ #2 sess-1 · ⊖ · fixture/test · high");
  const resumedFooter = resumedResultComp.render(120).join("\n");
  expect(resumedFooter).not.toContain("↻");
  expect(resumedFooter).not.toContain("⊖");
  expect(resumedFooter).toContain("after cancel");
  expect(resumedFooter).toContain("(session $0.03 · 180 tok)");

  // Scout immediately shows Read-only before renderResult and avoids duplicating it in the footer.
  const scoutCall = createRenderCall("scout");
  const scoutArgs = { description: "Trace", task: "Locate symbol" };
  expect(scoutCall(scoutArgs, theme, { expanded: false, state: {} } as any).render(100)[0].trimEnd()).toBe("scout · ⊖");
  const scoutState: Record<string, unknown> = {};
  const scoutCallComp = scoutCall(scoutArgs, theme, { expanded: false, state: scoutState } as any);
  const scoutResultComp = renderResult(
    {
      content: [{ type: "text", text: "a.ts:1" }],
      details: makeDetails({
        writeBoundary: "advisory-readonly",
        uiBadge: "Read-only",
        parentModel: "fixture/parent",
        effectiveModel: "magpie/group/scout",
        requestedThinking: "low",
        effectiveThinking: "low",
      }),
    },
    { expanded: false, isPartial: false },
    theme,
    { args: scoutArgs, state: scoutState, isError: false } as any,
  );
  expect(scoutCallComp.render(120)[0].trimEnd()).toBe("scout · ⊖ · magpie/group/scout · low");
  expect(scoutResultComp.render(120).join("\n")).not.toContain("⊖");
});

test("HTML export order (renderCall rendered before renderResult) avoids duplicating Blind while preserving model and thinking in footer", () => {
  const oracleCall = createRenderCall("oracle");
  const state: Record<string, unknown> = {};
  const args = { task: "Review" };
  const details = makeDetails({
    uiBadge: "Blind",
    parentModel: "fixture/parent",
    effectiveModel: "openai-codex/gpt-6.2-astra",
    effectiveThinking: "xhigh",
  });

  // HTML export renders callComponent to text before invoking renderResult.
  const callText = oracleCall(args, theme, { expanded: false, state } as any).render(100).join("\n");
  expect(callText.split("\n")[0].trimEnd()).toBe("oracle · ◌");

  const resultExpanded = renderResult(
    { content: [{ type: "text", text: "Done" }], details },
    { expanded: true, isPartial: false },
    theme,
    { args, state, isError: false } as any,
  ).render(120).join("\n");
  expect(resultExpanded).not.toContain("◌");
  expect(resultExpanded).toContain("openai-codex/gpt-6.2-astra");
  expect(resultExpanded).toContain("xhigh");
});

test("renderResult shimmers running thinking states on a real theme, keeps tool/settled lines static, and honors NO_COLOR", () => {
  const realTheme = createRealTheme("dark");
  const savedNoColor = process.env.NO_COLOR;
  vi.useFakeTimers();
  try {
    // Running ThinkingEntry shimmers across frames.
    vi.setSystemTime(400);
    const liveThinking = renderResult(
      {
        content: [],
        details: makeDetails({
          status: "running",
          activity: "Thinking",
          entries: [{ kind: "thinking", id: "t1", text: "", status: "running", startedAt: 0 }],
        }),
      },
      { expanded: false, isPartial: true },
      realTheme,
      {} as any,
    );
    const thinkFrame1 = liveThinking.render(80).join("\n");
    vi.setSystemTime(640);
    const thinkFrame2 = liveThinking.render(80).join("\n");
    expect(stripTerminalSequences(thinkFrame1)).toContain("… Thinking…");
    expect(thinkFrame1).not.toBe(thinkFrame2);

    // Bottom activity === "Thinking" (before ThinkingEntry exists) also shimmers.
    vi.setSystemTime(400);
    const earlyThinking = renderResult(
      {
        content: [],
        details: makeDetails({ status: "running", activity: "Thinking", entries: [] }),
      },
      { expanded: false, isPartial: true },
      realTheme,
      {} as any,
    );
    const early1 = earlyThinking.render(80).join("\n");
    vi.setSystemTime(640);
    const early2 = earlyThinking.render(80).join("\n");
    expect(stripTerminalSequences(early1)).toContain("… Thinking…");
    expect(early1).not.toBe(early2);

    // Running tool call and non-thinking activity line stay static.
    vi.setSystemTime(400);
    const liveToolRun = renderResult(
      {
        content: [],
        details: makeDetails({
          status: "running",
          activity: "Running 1 tool…",
          running: 1,
          entries: [
            { kind: "tool", id: "c1", name: "read", argsJson: '{"path":"/repo/a.ts"}', status: "running", startedAt: 0 },
          ],
        }),
      },
      { expanded: false, isPartial: true },
      realTheme,
      { cwd: "/repo" } as any,
    );
    const lines1 = liveToolRun.render(80);
    vi.setSystemTime(640);
    expect(liveToolRun.render(80)).toEqual(lines1);

    // Settled thinking entry stays static across frames.
    const settled = renderResult(
      {
        content: [{ type: "text", text: "Done" }],
        details: makeDetails({
          entries: [{ kind: "thinking", id: "t1", text: "ok", status: "ok", startedAt: 0, durationMs: 200 }],
        }),
      },
      { expanded: false, isPartial: false },
      realTheme,
      {} as any,
    );
    vi.setSystemTime(400);
    const settled1 = settled.render(80);
    vi.setSystemTime(640);
    expect(settled.render(80)).toEqual(settled1);

    // NO_COLOR suppresses thinking shimmer across frames.
    process.env.NO_COLOR = "1";
    vi.setSystemTime(400);
    const noColor1 = liveThinking.render(80).join("\n");
    vi.setSystemTime(640);
    expect(liveThinking.render(80).join("\n")).toBe(noColor1);
  } finally {
    vi.useRealTimers();
    if (savedNoColor === undefined) delete process.env.NO_COLOR;
    else process.env.NO_COLOR = savedNoColor;
  }
});

test("formatJsForDisplay expands minified codemode scripts and preserves clean or truncated code", () => {
  const clean = "await tools.read({});\nawait tools.grep({});";
  expect(formatJsForDisplay(clean)).toBe(clean);

  const commented = "// @options: {\"timeout_ms\": 1000}\n// Score options\nreturn 1;";
  expect(formatJsForDisplay(commented)).toBe(commented);

  const minified =
    'const paths=load("paths").filter(f=>f.startsWith("agents/skills/"));'
    + 'const links=paths.flatMap(s=>[...load(s).matchAll(/\\]\\(([^\\s)]+(?:\\s+[^\\s)]+)?)\\)/gm)].filter(m=>!m[1].includes(\'://\')).map(m=>{const target=s.split(\'/\');target.pop();for(const part of m[1].split(\'#\')[0].split(\'/\'))part===\'..\'?target.pop():target.push(part);return [s,target.join(\'/\'),m[1].split(\'#\')[1]]}));'
    + 'text({links:links.length,p99Gain:590/90,meanGain:100/90});';
  const formatted = formatJsForDisplay(minified);
  expect(formatted.split("\n").length).toBeGreaterThan(8);
  expect(formatted).toContain('const paths = load("paths").filter(f => f.startsWith("agents/skills/"));');
  expect(formatted).toContain("/\\]\\(([^\\s)]+(?:\\s+[^\\s)]+)?)\\)/gm");
  expect(formatted).toContain("for (const part of m[1].split('#')[0].split('/'))");
  expect(formatted).toContain("part === '..' ? target.pop() : target.push(part);");
  expect(formatted).toContain("p99Gain: 590 / 90");

  const truncated = 'const r=await Promise.allSettled([tools.bash({command:"git status --short",timeout:7}),tools.read({path:"a';
  const truncOut = formatJsForDisplay(truncated);
  expect(truncOut).toContain("const r = await Promise.allSettled(");
  expect(truncOut).toContain('tools.read({ path: "a');

  const demo =
    'const pct=(xs,k)=>[xs.reduce((x,y)=>x+y,0)/xs.length,xs[Math.ceil(xs.length*k)-1]];'
    + 'const files=r[0].status==="fulfilled"?String(r[0].value).split(/\\r?\\n/).filter(Boolean):[];'
    + 'const hits=r[1].status==="fulfilled"?String(r[1].value).split(/\\r?\\n/).filter(Boolean).map(line=>{const m=line.match(/^([^:]+):(\\d+):/);return m?{file:m[1],line:Number(m[2])}:{raw:line.slice(0,40)}}):[];';
  const demoOut = formatJsForDisplay(demo);
  expect(demoOut).toContain("const pct = (xs, k) =>");
  expect(demoOut).toContain("String(r[0].value)");
  expect(demoOut).toContain(") : [];");
  expect(demoOut).toContain("\n  .split(/\\r?\\n/).filter(Boolean).map(line => {\n    const m = line.match(");
  expect(demoOut).toContain("\n  }) : [];");
});
