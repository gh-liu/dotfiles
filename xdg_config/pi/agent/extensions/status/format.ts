import { homedir } from "node:os";
import type { Theme } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";

export const MAX_BRANCH_WIDTH = 32;
export const MAX_DIRECTORY_WIDTH = 32;
export const MAX_SESSION_NAME_WIDTH = 32;

const GRAPHEME_SEGMENTER = new Intl.Segmenter(undefined, { granularity: "grapheme" });

export const NORD = {
  blue: [129, 161, 193], // nord9
  purple: [180, 142, 173], // nord15
  cyan: [136, 192, 208], // nord8
  amber: [235, 203, 139], // nord13
  red: [191, 97, 106], // nord11
  green: [163, 190, 140], // nord14
  primary: [216, 222, 233], // nord4
  muted: [82, 90, 108], // nord3.5
} as const;

export type NordColor = keyof typeof NORD;

export function paint(theme: Theme, color: NordColor, text: string): string {
  if (process.env.NO_COLOR) {
    const fallback =
      color === "red"
        ? "error"
        : color === "amber"
          ? "warning"
          : color === "muted"
            ? "muted"
            : color === "green"
              ? "success"
              : "text";
    return theme.fg(fallback, text);
  }
  const [red, green, blue] = NORD[color];
  return `\u001b[38;2;${red};${green};${blue}m${text}\u001b[39m`;
}

export function formatTokens(value: number): string {
  const safe = Number.isFinite(value) ? Math.max(0, value) : 0;
  if (safe < 1_000) return String(safe);
  if (safe < 10_000) return `${(safe / 1_000).toFixed(1)}k`;
  if (safe < 1_000_000) return `${Math.round(safe / 1_000)}k`;
  if (safe < 10_000_000) return `${(safe / 1_000_000).toFixed(1)}M`;
  return `${Math.round(safe / 1_000_000)}M`;
}

function takeGraphemes(value: string, count: number): string {
  return Array.from(GRAPHEME_SEGMENTER.segment(value), ({ segment }) => segment)
    .slice(0, count)
    .join("");
}

function abbreviateDirectoryName(name: string, initials: number): string {
  const abbreviated = !name.startsWith(".") || name === "." || name === ".."
    ? takeGraphemes(name, initials)
    // A lone dot is not useful, so hidden directories always retain one name initial.
    : `.${takeGraphemes(name.slice(1), Math.max(1, initials - 1))}`;
  return abbreviated === name ? name : `${abbreviated}…`;
}

export function formatDirectory(
  cwd: string,
  maxWidth = MAX_DIRECTORY_WIDTH,
  home = homedir(),
): string {
  if (maxWidth <= 0) return "";
  const display = home && cwd === home
    ? "~"
    : home && cwd.startsWith(`${home}/`)
      ? `~${cwd.slice(home.length)}`
      : cwd;
  if (visibleWidth(display) <= maxWidth) return display;

  const parts = display.split("/");
  if (parts.length <= 2) return truncateToWidth(display, maxWidth, "…");

  const abbreviated = (initials: number) => parts
    .map((part, index) => index > 0 && index < parts.length - 1
      ? abbreviateDirectoryName(part, initials)
      : part)
    .join("/");
  for (const initials of [2, 1]) {
    const candidate = abbreviated(initials);
    if (visibleWidth(candidate) <= maxWidth) return candidate;
  }

  const prefix = parts[0] ? `${parts[0]}/…/` : "/…/";
  const leafWidth = maxWidth - visibleWidth(prefix);
  if (leafWidth <= 0) return truncateToWidth(prefix, maxWidth, "");
  return `${prefix}${truncateToWidth(parts.at(-1) ?? "", leafWidth, "…")}`;
}
