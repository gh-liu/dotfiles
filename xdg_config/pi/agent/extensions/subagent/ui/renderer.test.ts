import { initTheme, type Theme } from "@earendil-works/pi-coding-agent";
import { hyperlink, resetCapabilitiesCache, setCapabilityOverrides, visibleWidth } from "@earendil-works/pi-tui";
import { afterEach, beforeAll, expect, test } from "vitest";
import type { Details, TimelineEntry, ToolCallEntry } from "../types.ts";
import { duration, formatToolCall } from "./format.ts";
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
  const renderCall = createRenderCall("subagent");
  const badTask = renderCall({ task: 123 as unknown as string }, theme, {} as any).render(80).join("\n");
  expect(badTask).toContain("subagent [invalid arg]");

  const badDesc = renderCall({ description: { nested: true } as unknown as string, task: "Inspect" }, theme, {} as any)
    .render(80)
    .join("\n");
  expect(badDesc).toContain("subagent [invalid arg]");
  expect(badDesc).toContain("Inspect");

  const valid = renderCall({ description: "Check", task: "Inspect" }, theme, {} as any).render(80).join("\n");
  expect(valid).not.toContain("[invalid arg]");
  expect(valid).toContain("Check");
});

test("renderResult shows Child session path when expanded and entries are truncated even if omitted is 0 and run succeeded", () => {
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

  const clean = render([
    { kind: "thinking", id: "t1", text: "Short", status: "ok", startedAt: 1_000, durationMs: 100 },
    { kind: "tool", id: "c1", name: "read", argsJson: '{"path":"a.ts"}', status: "ok", startedAt: 1_100, durationMs: 50 },
  ]);
  expect(clean).not.toContain("Child session:");

  const thinkingEntries: TimelineEntry[] = [
    { kind: "thinking", id: "t1", text: "Long", truncated: true, status: "ok", startedAt: 1_000, durationMs: 100 },
  ];
  expect(render(thinkingEntries, false)).not.toContain("Child session:");
  expect(render(thinkingEntries, true)).toContain(`Child session: ${sessionFile}`);

  const argsEntries: TimelineEntry[] = [
    { kind: "tool", id: "c1", name: "codemode", argsJson: '{"code":"x"}', argsTruncated: true, status: "ok", startedAt: 1_100, durationMs: 50 },
  ];
  expect(render(argsEntries, false)).not.toContain("Child session:");
  expect(render(argsEntries, true)).toContain(`Child session: ${sessionFile}`);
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
});
