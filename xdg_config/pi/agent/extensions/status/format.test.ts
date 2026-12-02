import { homedir } from "node:os";
import { afterEach, describe, expect, test, vi } from "vitest";
import type { Theme } from "@earendil-works/pi-coding-agent";
import { stripTerminalSequences, visibleWidth } from "@earendil-works/pi-tui";
import { formatDirectory, formatTokens, paint } from "./format.ts";

afterEach(() => {
  vi.unstubAllEnvs();
});

const mockTheme = {
  fg: (token: string, text: string) => `<${token}:${text}>`,
} as unknown as Theme;

describe("formatDirectory", () => {
  test("keeps a path unchanged when it fits", () => {
    expect(formatDirectory(`${homedir()}/project`, 32)).toBe("~/project");
    expect(formatDirectory("/Users/demo", 32, "/Users/demo")).toBe("~");
  });

  test("marks abbreviated parents and prefers two initials before using one", () => {
    expect(formatDirectory(`${homedir()}/tools/dotfiles/xdg_config/pi/agent/extensions`, 32))
      .toBe("~/to…/do…/xd…/pi/ag…/extensions");
    expect(formatDirectory(`${homedir()}/alpha/bravo/charlie/extensions`, 21))
      .toBe("~/a…/b…/c…/extensions");
  });

  test("preserves a useful initial for hidden directories", () => {
    expect(formatDirectory(`${homedir()}/.config/alpha/extensions`, 20))
      .toBe("~/.c…/al…/extensions");
  });

  test("falls back to a middle ellipsis while preserving the final directory", () => {
    expect(formatDirectory(`${homedir()}/alpha/bravo/charlie/extensions`, 16))
      .toBe("~/…/extensions");
  });

  test("handles zero and extremely narrow widths", () => {
    expect(formatDirectory("/alpha/bravo/charlie", 0)).toBe("");
    const veryNarrow = formatDirectory("/alpha/bravo/charlie", 2);
    expect(stripTerminalSequences(veryNarrow)).toBe("/…");
    expect(visibleWidth(veryNarrow)).toBeLessThanOrEqual(2);
    const truncatedLeaf = formatDirectory("/superlongdirectoryname", 10);
    expect(stripTerminalSequences(truncatedLeaf)).toBe("/superlon…");
    expect(visibleWidth(truncatedLeaf)).toBeLessThanOrEqual(10);
  });
});

describe("formatTokens", () => {
  test("formats ranges and guards negative or non-finite inputs", () => {
    expect(formatTokens(0)).toBe("0");
    expect(formatTokens(-10)).toBe("0");
    expect(formatTokens(Number.NaN)).toBe("0");
    expect(formatTokens(Number.POSITIVE_INFINITY)).toBe("0");
    expect(formatTokens(999)).toBe("999");
    expect(formatTokens(1_250)).toBe("1.3k");
    expect(formatTokens(12_500)).toBe("13k");
    expect(formatTokens(1_500_000)).toBe("1.5M");
    expect(formatTokens(12_400_000)).toBe("12M");
  });
});

describe("paint", () => {
  test("uses truecolor ANSI escapes when NO_COLOR is unset or empty", () => {
    vi.stubEnv("NO_COLOR", undefined);
    expect(paint(mockTheme, "blue", "hi")).toBe("\u001b[38;2;129;161;193mhi\u001b[39m");

    // Empty NO_COLOR is treated as unset per no-color.org.
    vi.stubEnv("NO_COLOR", "");
    expect(paint(mockTheme, "green", "ok")).toBe("\u001b[38;2;163;190;140mok\u001b[39m");
  });

  test("falls back to semantic theme tokens when NO_COLOR is non-empty", () => {
    vi.stubEnv("NO_COLOR", "1");
    expect(paint(mockTheme, "red", "err")).toBe("<error:err>");
    expect(paint(mockTheme, "amber", "warn")).toBe("<warning:warn>");
    expect(paint(mockTheme, "muted", "dim")).toBe("<muted:dim>");
    expect(paint(mockTheme, "green", "ok")).toBe("<success:ok>");
    expect(paint(mockTheme, "blue", "info")).toBe("<text:info>");
    expect(paint(mockTheme, "purple", "think")).toBe("<text:think>");
    expect(paint(mockTheme, "cyan", "tool")).toBe("<text:tool>");
    expect(paint(mockTheme, "primary", "main")).toBe("<text:main>");
  });
});
