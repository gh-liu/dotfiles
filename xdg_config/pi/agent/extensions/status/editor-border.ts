import {
  CustomEditor,
  type ExtensionContext,
  type Theme,
} from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import { paint, type NordColor } from "./format.ts";
import type { StatusSnapshot } from "./snapshot.ts";

export type StatusEditorFactory = NonNullable<
  Parameters<ExtensionContext["ui"]["setEditorComponent"]>[0]
>;

export interface EditorBorderOptions {
  editorTheme: { borderColor: (text: string) => string };
  theme?: Theme;
  width: number;
  snapshot?: StatusSnapshot;
  position: "top" | "bottom";
  hiddenLineCount?: number;
}

export function renderEditorBorder({
  editorTheme,
  theme,
  width,
  snapshot,
  position,
  hiddenLineCount = 0,
}: EditorBorderOptions): string {
  if (width <= 0) return "";
  const thinking = snapshot?.thinking;
  const borderColor = theme
    ? theme.getThinkingBorderColor(thinking ?? "off")
    : editorTheme.borderColor;
  const fillBorder = (fillWidth: number, direction: "↑" | "↓"): string => {
    if (fillWidth <= 0) return "";
    if (hiddenLineCount <= 0) return borderColor("─".repeat(fillWidth));
    const label = ` ${direction} ${hiddenLineCount} more `;
    const labelWidth = visibleWidth(label);
    if (labelWidth + 2 <= fillWidth) {
      const left = Math.floor((fillWidth - labelWidth) / 2);
      const right = fillWidth - left - labelWidth;
      return borderColor(`${"─".repeat(left)}${label}${"─".repeat(right)}`);
    }
    if (labelWidth <= fillWidth) {
      return borderColor(`${label}${"─".repeat(fillWidth - labelWidth)}`);
    }
    return borderColor("─".repeat(fillWidth));
  };
  if (position === "bottom") {
    return fillBorder(width, "↓");
  }
  const semantic = (color: NordColor, text: string) => (theme ? paint(theme, color, text) : text);
  const providerText = snapshot?.provider ? semantic("muted", `(${snapshot.provider})`) : "";
  const modelText = snapshot?.model ? semantic("primary", snapshot.model) : "";
  const thinkingText = thinking
    ? theme ? theme.getThinkingBorderColor(thinking)(thinking) : thinking
    : "";
  const metadataText = [thinkingText, [modelText, providerText].filter(Boolean).join("")]
    .filter(Boolean)
    .join(" • ");
  if (!metadataText) {
    return fillBorder(width, "↑");
  }
  const rawSemantic = truncateToWidth(` ${metadataText} `, width, "");
  const semanticText = theme ? rawSemantic : editorTheme.borderColor(rawSemantic);
  const leftWidth = Math.max(0, width - visibleWidth(semanticText));
  return `${fillBorder(leftWidth, "↑")}${semanticText}`;
}

export interface StatusEditorDeps {
  getTheme: () => Theme | undefined;
  getSnapshot: () => StatusSnapshot | undefined;
}

export function createStatusEditorFactory({ getTheme, getSnapshot }: StatusEditorDeps): StatusEditorFactory {
  return (tui, editorTheme, keybindings) =>
    new (class StatusEditor extends CustomEditor {
      protected override renderTopBorder(width: number, hiddenLineCount: number): string {
        return renderEditorBorder({
          editorTheme,
          theme: getTheme(),
          width,
          snapshot: getSnapshot(),
          position: "top",
          hiddenLineCount,
        });
      }

      protected override renderBottomBorder(width: number, hiddenLineCount: number): string {
        return renderEditorBorder({
          editorTheme,
          theme: getTheme(),
          width,
          snapshot: getSnapshot(),
          position: "bottom",
          hiddenLineCount,
        });
      }
    })(tui, editorTheme, keybindings);
}
