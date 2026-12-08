import type { Theme, ThemeColor } from "@earendil-works/pi-coding-agent";
import { colorToOklch, mixColors, oklchColor, visibleWidth, wrapTextWithAnsi, type Color, type Component } from "@earendil-works/pi-tui";

export const SHIMMER_FRAME_MS = 80;
export const SHIMMER_CYCLE_MS = 1800;
export const SHIMMER_SWEEP_FRACTION = 0.65;

const MIN_BAND_RADIUS = 2.5;
const MAX_BAND_RADIUS = 4.5;
const INTENSITY_EPSILON = 0.02;
const GRAPHEME_SEGMENTER = new Intl.Segmenter(undefined, { granularity: "grapheme" });

interface ShimmerPalette {
  readonly base: Color;
  readonly peak: Color;
}

const paletteCache = new WeakMap<object, ShimmerPalette>();

function resolvePalette(theme: Theme): ShimmerPalette | undefined {
  if (process.env.NO_COLOR || typeof theme.style !== "function") return undefined;
  const colors = theme.colors;
  if (!colors || typeof colors !== "object") return undefined;
  const cached = paletteCache.get(colors);
  if (cached) return cached;

  const { dim, muted, mdLink, text } = colors;
  if (!dim || !muted || !mdLink || !text) return undefined;

  const base = mixColors(dim, muted, 0.35, "oklch");
  const tinted = mixColors(mdLink, text, 0.6, "oklch");
  const textL = colorToOklch(text).l;
  const tintedOklch = colorToOklch(tinted);
  // Ensure clear luminance separation even when mdLink is a dark ANSI fallback (e.g. indexed 4).
  const peakL = textL > tintedOklch.l ? Math.max(tintedOklch.l, textL * 0.92) : Math.min(tintedOklch.l, textL + 0.08);
  const peak = oklchColor(Math.min(1, Math.max(0, peakL)), tintedOklch.c, tintedOklch.h);

  const palette: ShimmerPalette = { base, peak };
  paletteCache.set(colors, palette);
  return palette;
}

/**
 * Render `text` with a calm sweeping highlight derived from the active Pi theme.
 * Falls back to `theme.fg(fallbackColor, text)` (or plain `text` when omitted)
 * when `NO_COLOR` is set or the theme does not expose resolved colors / `style()`.
 */
export function shimmerText(
  text: string,
  theme: Theme,
  fallbackColor?: ThemeColor,
  now = Date.now(),
): string {
  if (!text) return "";
  const palette = resolvePalette(theme);
  if (!palette) return fallbackColor ? theme.fg(fallbackColor, text) : text;

  const cyclePos = (((now % SHIMMER_CYCLE_MS) + SHIMMER_CYCLE_MS) % SHIMMER_CYCLE_MS) / SHIMMER_CYCLE_MS;
  if (cyclePos >= SHIMMER_SWEEP_FRACTION) {
    return theme.style(text, { fg: palette.base });
  }

  const segments: Array<{ text: string; center: number }> = [];
  let totalWidth = 0;
  for (const { segment } of GRAPHEME_SEGMENTER.segment(text)) {
    const width = visibleWidth(segment);
    segments.push({ text: segment, center: totalWidth + width / 2 });
    totalWidth += width;
  }
  if (totalWidth <= 0) return theme.style(text, { fg: palette.base });

  const sweepProgress = cyclePos / SHIMMER_SWEEP_FRACTION;
  const radius = Math.max(MIN_BAND_RADIUS, Math.min(MAX_BAND_RADIUS, totalWidth * 0.3));
  const beamCenter = -radius + sweepProgress * (totalWidth + 2 * radius);

  let output = "";
  let baseRun = "";
  const flushBase = () => {
    if (!baseRun) return;
    output += theme.style(baseRun, { fg: palette.base });
    baseRun = "";
  };

  for (const { text: segment, center } of segments) {
    const dist = Math.abs(center - beamCenter);
    const intensity = dist < radius ? 0.5 * (1 + Math.cos((Math.PI * dist) / radius)) : 0;
    if (intensity <= INTENSITY_EPSILON) {
      baseRun += segment;
    } else {
      flushBase();
      const fg = mixColors(palette.base, palette.peak, intensity, "oklch");
      output += theme.style(segment, { fg });
    }
  }
  flushBase();
  return output;
}

/** Lightweight single-line component whose rendered output updates once per shimmer frame bucket. */
export function shimmerLine(buildLine: (now: number) => string, nowFn: () => number = Date.now): Component {
  let cachedWidth: number | undefined;
  let cachedFrame: number | undefined;
  let cachedLines: readonly string[] | undefined;

  return {
    render(width) {
      const now = nowFn();
      const frame = Math.floor(now / SHIMMER_FRAME_MS);
      if (cachedLines !== undefined && cachedWidth === width && cachedFrame === frame) {
        return cachedLines;
      }
      const line = buildLine(now);
      const next: readonly string[] = line ? wrapTextWithAnsi(line, Math.max(1, width)) : [""];
      cachedWidth = width;
      cachedFrame = frame;
      cachedLines = next;
      return next;
    },
    invalidate() {
      cachedWidth = undefined;
      cachedFrame = undefined;
      cachedLines = undefined;
    },
  };
}
