import { afterEach, describe, expect, test, vi } from "vitest";
import type { Theme } from "@earendil-works/pi-coding-agent";
import { stripTerminalSequences, visibleWidth } from "@earendil-works/pi-tui";
import { renderEditorBorder } from "./editor-border.ts";
import type { StatusSnapshot } from "./snapshot.ts";

afterEach(() => {
  vi.unstubAllEnvs();
});

const mockTheme = {
  fg: (_token: string, text: string) => `\u001b[37m${text}\u001b[39m`,
  getThinkingBorderColor: (level: string) => (text: string) =>
    `\u001b[${level === "high" ? 35 : 36}m${text}\u001b[39m`,
} as unknown as Theme;

const sampleSnapshot: StatusSnapshot = {
  provider: "acme",
  model: "model",
  thinking: "high",
  input: 0,
  output: 0,
  cost: 0,
  usageAvailable: false,
  costAvailable: false,
  subscription: false,
  contextWindow: 100_000,
  autoCompact: true,
};

describe("renderEditorBorder", () => {
  test("renders thinking-colored top metadata and plain bottom border", () => {
    const top = renderEditorBorder({
      editorTheme: { borderColor: (text) => text },
      theme: mockTheme,
      width: 60,
      snapshot: sampleSnapshot,
      position: "top",
    });
    expect(stripTerminalSequences(top)).toContain("high • model(acme)");
    expect(top).toContain("\u001b[35mhigh\u001b[39m");
    expect(top).toContain("\u001b[35m────────────────");
    expect(visibleWidth(top)).toBe(60);

    const bottom = renderEditorBorder({
      editorTheme: { borderColor: (text) => text },
      theme: mockTheme,
      width: 60,
      snapshot: sampleSnapshot,
      position: "bottom",
    });
    expect(bottom).toBe(`\u001b[35m${"─".repeat(60)}\u001b[39m`);
  });

  test("renders scroll overflow indicators and clamps to narrow widths", () => {
    const top = renderEditorBorder({
      editorTheme: { borderColor: (text) => text },
      theme: mockTheme,
      width: 60,
      snapshot: sampleSnapshot,
      position: "top",
      hiddenLineCount: 4,
    });
    expect(stripTerminalSequences(top)).toContain("↑ 4 more");
    expect(stripTerminalSequences(top)).toContain("high • model(acme)");
    expect(visibleWidth(top)).toBe(60);

    const bottom = renderEditorBorder({
      editorTheme: { borderColor: (text) => text },
      theme: mockTheme,
      width: 40,
      snapshot: sampleSnapshot,
      position: "bottom",
      hiddenLineCount: 3,
    });
    expect(stripTerminalSequences(bottom)).toContain("↓ 3 more");
    expect(visibleWidth(bottom)).toBe(40);

    const narrow = renderEditorBorder({
      editorTheme: { borderColor: (text) => text },
      theme: mockTheme,
      width: 12,
      snapshot: sampleSnapshot,
      position: "top",
    });
    expect(visibleWidth(narrow)).toBeLessThanOrEqual(12);
    expect(renderEditorBorder({
      editorTheme: { borderColor: (text) => text },
      theme: mockTheme,
      width: 0,
      snapshot: sampleSnapshot,
      position: "top",
    })).toBe("");
  });

  test("falls back to editorTheme.borderColor without double-wrapping when theme is absent", () => {
    const emptySnapshot: StatusSnapshot = {
      ...sampleSnapshot,
      provider: undefined,
      model: undefined,
      thinking: undefined,
    };
    const editorTheme = { borderColor: (text: string) => `[${text}]` };

    const top = renderEditorBorder({
      editorTheme,
      theme: undefined,
      width: 20,
      snapshot: emptySnapshot,
      position: "top",
    });
    const bottom = renderEditorBorder({
      editorTheme,
      theme: undefined,
      width: 20,
      snapshot: emptySnapshot,
      position: "bottom",
    });
    expect(top).toBe(`[${"─".repeat(20)}]`);
    expect(bottom).toBe(`[${"─".repeat(20)}]`);
    expect(top).not.toContain("[[");
    expect(bottom).not.toContain("[[");
  });
});
