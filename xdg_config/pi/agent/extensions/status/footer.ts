import type { Theme } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import { ACTIVITY_DISPLAY, formatActivityLabel, type Activity } from "./activity.ts";
import {
  formatDirectory,
  formatTokens,
  MAX_BRANCH_WIDTH,
  MAX_DIRECTORY_WIDTH,
  MAX_SESSION_NAME_WIDTH,
  paint,
  type NordColor,
} from "./format.ts";
import type { StatusSnapshot } from "./snapshot.ts";

export interface StatusItem {
  readonly id: string;
  readonly text: string;
  readonly zone: "left" | "right";
  readonly dropRank: number;
  readonly required?: boolean;
}

export interface StatusLineInput {
  theme: Theme;
  activity: Activity;
  spinnerFrame: number;
  snapshot: StatusSnapshot;
  branch: string | null;
  cwd: string;
}

export interface RenderStatusLineInput extends StatusLineInput {
  width: number;
}

export function buildStatusItems({
  theme,
  activity,
  spinnerFrame,
  snapshot,
  branch,
  cwd,
}: StatusLineInput): StatusItem[] {
  const contextColor: NordColor =
    snapshot.contextPercent !== undefined && snapshot.contextPercent >= 90
      ? "red"
      : snapshot.contextPercent !== undefined && snapshot.contextPercent >= 70
        ? "amber"
        : "blue";
  const contextValue = `${
    snapshot.contextPercent === undefined ? "?" : `${snapshot.contextPercent.toFixed(1)}%`
  }${snapshot.contextWindow > 0 ? `/${formatTokens(snapshot.contextWindow)}` : ""}${
    snapshot.autoCompact ? " (auto)" : ""
  }`;
  const metric = (label: string, value: string, color: NordColor) =>
    `${paint(theme, "muted", label)} ${paint(theme, color, value)}`;
  const display = ACTIVITY_DISPLAY[activity];
  const activityText = formatActivityLabel(activity, spinnerFrame);

  return [
    {
      id: "activity",
      zone: "left",
      text: paint(theme, display.color, ` ${activityText} `),
      dropRank: 30,
    },
    {
      id: "directory",
      zone: "left",
      text: paint(theme, "muted", truncateToWidth(formatDirectory(cwd), MAX_DIRECTORY_WIDTH, "…")),
      dropRank: 10,
    },
    ...(branch
      ? [
        {
          id: "branch",
          zone: "left" as const,
          text: paint(theme, "green", truncateToWidth(branch, MAX_BRANCH_WIDTH, "…")),
          dropRank: 20,
        },
      ]
      : []),
    ...(snapshot.sessionName
      ? [
        {
          id: "session",
          zone: "left" as const,
          text: paint(theme, "primary", truncateToWidth(snapshot.sessionName, MAX_SESSION_NAME_WIDTH, "…")),
          dropRank: 15,
        },
      ]
      : []),
    {
      id: "input",
      zone: "right",
      text: metric("in", snapshot.usageAvailable ? formatTokens(snapshot.input) : "—", "blue"),
      dropRank: 40,
    },
    {
      id: "output",
      zone: "right",
      text: metric("out", snapshot.usageAvailable ? formatTokens(snapshot.output) : "—", "purple"),
      dropRank: 40,
    },
    {
      id: "cache",
      zone: "right",
      text: metric(
        "cache",
        snapshot.cacheHit === undefined ? "—" : `${Math.round(snapshot.cacheHit)}%`,
        "cyan",
      ),
      dropRank: 50,
    },
    {
      id: "cost",
      zone: "right",
      text: `${paint(
        theme,
        "amber",
        snapshot.costAvailable ? `$${snapshot.cost.toFixed(3)}` : "$—",
      )}${snapshot.subscription ? paint(theme, "muted", " (sub)") : ""}`,
      dropRank: 20,
    },
    {
      id: "context",
      zone: "right",
      text: metric("ctx", contextValue, contextColor),
      dropRank: Number.POSITIVE_INFINITY,
      required: true,
    },
  ];
}

export function layoutStatusLine(items: readonly StatusItem[], width: number): string {
  if (width <= 0) return "";
  const active = [...items];
  const renderZone = (zone: StatusItem["zone"], separator: string) =>
    active
      .filter((item) => item.zone === zone)
      .map((item) => item.text)
      .join(separator);
  const left = () => renderZone("left", " · ");
  const right = () => renderZone("right", "  ");
  const measured = () => visibleWidth(left()) + visibleWidth(right()) + (left() && right() ? 2 : 0);

  for (const item of items
    .filter((candidate) => !candidate.required)
    .sort((a, b) => a.dropRank - b.dropRank)) {
    if (measured() <= width) break;
    const index = active.findIndex((candidate) => candidate.id === item.id);
    if (index >= 0) active.splice(index, 1);
  }

  const leftText = left();
  const rightText = right();
  const gap = width - visibleWidth(leftText) - visibleWidth(rightText);
  const line =
    leftText && rightText && gap >= 2
      ? `${leftText}${" ".repeat(gap)}${rightText}`
      : [leftText, rightText].filter(Boolean).join("  ");
  return truncateToWidth(line, width, "");
}

export function renderStatusLine({ width, ...input }: RenderStatusLineInput): string {
  const usableWidth = Math.max(0, width - 1);
  if (usableWidth <= 0) return "";
  return layoutStatusLine(buildStatusItems(input), usableWidth);
}
