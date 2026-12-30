import type { Theme } from "@earendil-works/pi-coding-agent";
import { stripTerminalSequences, visibleWidth } from "@earendil-works/pi-tui";
import { afterEach, beforeEach, expect, test } from "vitest";
import { createRealTheme } from "../../test-helpers.ts";
import {
  SHIMMER_CYCLE_MS,
  SHIMMER_FRAME_MS,
  SHIMMER_SWEEP_FRACTION,
  shimmerLine,
  shimmerText,
} from "./shimmer.ts";

const mockTheme = {
  fg: (color: string, value: string) => `<${color}>${value}</${color}>`,
  bold: (value: string) => value,
} as Theme;

const savedNoColor = process.env.NO_COLOR;

beforeEach(() => { delete process.env.NO_COLOR; });

afterEach(() => {
  if (savedNoColor === undefined) delete process.env.NO_COLOR;
  else process.env.NO_COLOR = savedNoColor;
});

function extractFgSequences(ansi: string): string[] {
  return [...ansi.matchAll(/\x1b\[38;(?:2;\d+;\d+;\d+|5;\d+)m/g)].map((m) => m[0]);
}

test("falls back to plain text or optional theme.fg when NO_COLOR is set or theme lacks resolved colors", () => {
  expect(shimmerText("Thinking…", mockTheme, undefined, 500)).toBe("Thinking…");
  expect(shimmerText("Thinking…", mockTheme, "toolTitle", 500)).toBe("<toolTitle>Thinking…</toolTitle>");
  expect(shimmerText("", mockTheme, "muted", 500)).toBe("");

  const dark = createRealTheme("dark");
  expect(extractFgSequences(shimmerText("Thinking…", dark, undefined, 500)).length).toBeGreaterThan(0);

  process.env.NO_COLOR = "1";
  expect(shimmerText("Thinking…", dark, undefined, 500)).toBe("Thinking…");
  expect(shimmerText("Waiting for model…", dark, "muted", 500)).toBe(dark.fg("muted", "Waiting for model…"));
});

test("sweeps multiple foreground colors during active phase and rests at base color during pause on dark and light themes", () => {
  for (const name of ["dark", "light"] as const) {
    const realTheme = createRealTheme(name);
    const sweepMid = Math.floor(SHIMMER_CYCLE_MS * SHIMMER_SWEEP_FRACTION * 0.5);
    const sweepLater = Math.floor(SHIMMER_CYCLE_MS * SHIMMER_SWEEP_FRACTION * 0.75);
    const pauseTime = Math.floor(SHIMMER_CYCLE_MS * (SHIMMER_SWEEP_FRACTION + 0.15));

    const label = "Waiting for model…";
    const mid = shimmerText(label, realTheme, "muted", sweepMid);
    const later = shimmerText(label, realTheme, "muted", sweepLater);
    const paused = shimmerText(label, realTheme, "muted", pauseTime);

    expect(stripTerminalSequences(mid)).toBe(label);
    expect(stripTerminalSequences(later)).toBe(label);
    expect(stripTerminalSequences(paused)).toBe(label);
    expect(visibleWidth(mid)).toBe(visibleWidth(label));

    // Active sweep emits a gradient of distinct foreground colors and shifts across frames.
    expect(new Set(extractFgSequences(mid)).size).toBeGreaterThanOrEqual(3);
    expect(mid).not.toBe(later);

    // Pause phase renders with a single uniform base color.
    expect(new Set(extractFgSequences(paused)).size).toBe(1);
    expect(paused).not.toBe(mid);
  }

  // 256-color terminal mode emits indexed SGR 38;5;N sequences without throwing.
  const theme256 = createRealTheme("dark", "256color");
  const out256 = shimmerText("Waiting for model…", theme256, "muted", 500);
  expect(stripTerminalSequences(out256)).toBe("Waiting for model…");
  expect(out256).toMatch(/\x1b\[38;5;\d+m/);
});

test("preserves grapheme integrity and visible width for CJK, emoji, and ellipsis text", () => {
  const dark = createRealTheme("dark");
  const text = "正在思考 🚀…";
  const rendered = shimmerText(text, dark, "muted", 500);
  expect(stripTerminalSequences(rendered)).toBe(text);
  expect(visibleWidth(rendered)).toBe(visibleWidth(text));
  expect(new Set(extractFgSequences(rendered)).size).toBeGreaterThanOrEqual(2);
});

test("shimmerLine caches within the same frame bucket, updates on the next frame, and wraps cleanly", () => {
  const dark = createRealTheme("dark");
  let now = 320;
  let calls = 0;
  const component = shimmerLine((t) => {
    calls++;
    return shimmerText("Thinking…", dark, undefined, t);
  }, () => now);

  const first = component.render(40);
  expect(calls).toBe(1);

  now = 320 + SHIMMER_FRAME_MS - 1;
  expect(component.render(40)).toBe(first);
  expect(calls).toBe(1);

  now = 320 + SHIMMER_FRAME_MS;
  const second = component.render(40);
  expect(calls).toBe(2);
  expect(second).not.toBe(first);
  expect(second[0]).not.toBe(first[0]);

  const wrapped = component.render(4);
  expect(wrapped.length).toBeGreaterThan(1);
  for (const line of wrapped) expect(visibleWidth(line)).toBeLessThanOrEqual(4);

  component.invalidate();
  component.render(4);
  expect(calls).toBe(4);
});
