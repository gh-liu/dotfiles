import { afterEach, describe, expect, test, vi } from "vitest";
import type { Theme } from "@earendil-works/pi-coding-agent";
import { stripTerminalSequences, visibleWidth } from "@earendil-works/pi-tui";
import { buildStatusItems, layoutStatusLine, renderStatusLine } from "./footer.ts";
import type { StatusSnapshot } from "./snapshot.ts";

afterEach(() => {
  vi.unstubAllEnvs();
});

const mockTheme = {
  fg: (token: string, text: string) => `\u001b[37m${token}:${text}\u001b[39m`,
} as unknown as Theme;

const baseSnapshot: StatusSnapshot = {
  provider: "example",
  model: "model",
  sessionName: "Fix bookmarks",
  thinking: "medium",
  input: 1_200,
  output: 340,
  cacheHit: 60,
  cost: 0.025,
  usageAvailable: true,
  costAvailable: true,
  subscription: false,
  contextPercent: 12.5,
  contextWindow: 100_000,
  autoCompact: true,
};

describe("footer rendering and responsive layout", () => {
  test("renders left and right zones with directory, branch, session name, and metrics", () => {
    const line = stripTerminalSequences(
      renderStatusLine({
        theme: mockTheme,
        width: 200,
        activity: "ready",
        spinnerFrame: 0,
        snapshot: baseSnapshot,
        branch: "main",
        cwd: "/project",
      }),
    );
    expect(line).toContain(" ● READY  · /project · main · Fix bookmarks");
    expect(line).toContain("in 1.2k  out 340  cache 60%  $0.025  ctx 12.5%/100k (auto)");
    expect(visibleWidth(line)).toBeLessThanOrEqual(199);
  });

  test("truncates long CJK session names and drops lower-priority items before context", () => {
    const longSession: StatusSnapshot = {
      ...baseSnapshot,
      sessionName: "会话".repeat(20),
    };
    const wide = stripTerminalSequences(
      renderStatusLine({
        theme: mockTheme,
        width: 300,
        activity: "ready",
        spinnerFrame: 0,
        snapshot: longSession,
        branch: "master",
        cwd: "/project",
      }),
    );
    expect(wide).toContain("master · " + "会话".repeat(7) + "会…");
    expect(wide).not.toContain("会话".repeat(20));

    // At 60 columns, session name drops while required context stays intact.
    const narrow = stripTerminalSequences(
      renderStatusLine({
        theme: mockTheme,
        width: 60,
        activity: "ready",
        spinnerFrame: 0,
        snapshot: longSession,
        branch: "master",
        cwd: "/project",
      }),
    );
    expect(narrow).not.toContain("会话");
    expect(narrow).toContain("ctx 12.5%/100k (auto)");
    expect(visibleWidth(narrow)).toBeLessThanOrEqual(59);
  });

  test("drops directory -> session -> branch/cost in rank order before dropping activity and metrics", () => {
    const items = buildStatusItems({
      theme: mockTheme,
      activity: "ready",
      spinnerFrame: 0,
      snapshot: baseSnapshot,
      branch: "feature/status",
      cwd: "/workspace/dotfiles",
    });

    // Drop directory first (rank 10), keeping session (rank 15) and branch (rank 20).
    const plain = (width: number) => stripTerminalSequences(layoutStatusLine(items, width));
    expect(plain(115)).not.toContain("/workspace/dotfiles");
    expect(plain(115)).toContain("Fix bookmarks");
    expect(plain(115)).toContain("feature/status");

    // Narrower still: drops session (rank 15) before branch (rank 20).
    expect(plain(98)).not.toContain("Fix bookmarks");
    expect(plain(98)).toContain("feature/status");

    // Very narrow: keeps required context even when all optional items are dropped.
    expect(plain(24)).toContain("ctx 12.5%/100k (auto)");
  });

  test("keeps tool activity ahead of token totals and cache in a split pane", () => {
    const render = (width: number) => stripTerminalSequences(renderStatusLine({
      theme: mockTheme,
      width,
      activity: "running_tools",
      spinnerFrame: 0,
      snapshot: { ...baseSnapshot, input: 32_000_000, output: 1_100_000 },
      branch: null,
      cwd: "/project",
    }));

    expect(render(70)).toContain("in 32M  out 1.1M  cache 60%");
    expect(render(69)).toContain("RUNNING TOOLS");
    expect(render(69)).toContain("cache 60%");
    expect(render(45)).toContain("RUNNING TOOLS");
    expect(render(45)).toContain("ctx 12.5%/100k (auto)");
  });

  test("colors context usage thresholds and honors NO_COLOR", () => {
    vi.stubEnv("NO_COLOR", undefined);
    const low = renderStatusLine({
      theme: mockTheme,
      width: 120,
      activity: "ready",
      spinnerFrame: 0,
      snapshot: { ...baseSnapshot, contextPercent: 50 },
      branch: null,
      cwd: "/p",
    });
    const warn = renderStatusLine({
      theme: mockTheme,
      width: 120,
      activity: "ready",
      spinnerFrame: 0,
      snapshot: { ...baseSnapshot, contextPercent: 75 },
      branch: null,
      cwd: "/p",
    });
    const high = renderStatusLine({
      theme: mockTheme,
      width: 120,
      activity: "ready",
      spinnerFrame: 0,
      snapshot: { ...baseSnapshot, contextPercent: 95 },
      branch: null,
      cwd: "/p",
    });
    expect(low).toContain("\u001b[38;2;129;161;193m50.0%");
    expect(warn).toContain("\u001b[38;2;235;203;139m75.0%");
    expect(high).toContain("\u001b[38;2;191;97;106m95.0%");

    vi.stubEnv("NO_COLOR", "1");
    const noColorHigh = renderStatusLine({
      theme: mockTheme,
      width: 120,
      activity: "ready",
      spinnerFrame: 0,
      snapshot: { ...baseSnapshot, contextPercent: 95 },
      branch: null,
      cwd: "/p",
    });
    expect(noColorHigh).not.toContain("\u001b[38;2;");
    expect(noColorHigh).toContain("error:95.0%");
  });
});
