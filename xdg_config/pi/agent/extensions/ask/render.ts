import type { AgentToolResult, Theme, ToolRenderResultOptions } from "@earendil-works/pi-coding-agent";
import { Text, truncateToWidth, visibleWidth, wrapTextWithAnsi, type Component } from "@earendil-works/pi-tui";
import type { AskQuestionDetails, AskQuestionParams, QuestionAnswer } from "./types.ts";

export interface QuestionRenderContext {
  isPartial: boolean;
}

/** Strip terminal escape sequences and control characters while keeping Unicode text. */
export function sanitizeDisplay(text: string): string {
  return text
    .replace(/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, "")
    .replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, "")
    .replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f]/g, "")
    .replace(/\r?\n+/g, " ")
    .replace(/\t/g, "  ")
    .trim();
}

export function wrapPrefixedLines(
  prefix: string,
  styledText: string,
  width: number,
  continuationPrefix?: string,
): string[] {
  const safeWidth = Math.max(1, width);
  const prefixWidth = visibleWidth(prefix);
  if (prefixWidth >= safeWidth) {
    return wrapTextWithAnsi(`${prefix}${styledText}`, safeWidth).map((line) =>
      truncateToWidth(line, safeWidth, ""),
    );
  }
  const cont = continuationPrefix ?? " ".repeat(prefixWidth);
  const contWidth = visibleWidth(cont);
  const contentWidth = Math.max(1, safeWidth - Math.max(prefixWidth, contWidth));
  const wrapped = wrapTextWithAnsi(styledText, contentWidth);
  const rows = wrapped.length > 0 ? wrapped : [""];
  return rows.map((line, index) =>
    truncateToWidth(`${index === 0 ? prefix : cont}${line}`, safeWidth, ""),
  );
}

export function formatAnswerSummary(answer: QuestionAnswer): string {
  if (answer.status === "skipped") return "(skipped)";
  const parts: string[] = [...answer.selected];
  if (answer.customText) parts.push(answer.customText);
  return parts.length > 0 ? parts.join(" · ") : "(skipped)";
}

const EMPTY_COMPONENT: Component = {
  render: () => [],
  invalidate() {},
};

export function renderQuestionCall(
  args: Partial<AskQuestionParams> | undefined,
  theme: Theme,
  context: QuestionRenderContext,
): Component {
  // Hide the call header once the final result is present (both live and on /resume replay).
  if (!context.isPartial) {
    return EMPTY_COMPONENT;
  }

  const questions = Array.isArray(args?.questions) ? args.questions : [];
  const firstPrompt = typeof questions[0]?.question === "string" ? sanitizeDisplay(questions[0].question) : "";
  const summary =
    questions.length > 1
      ? `${firstPrompt || "Asking questions…"} (${questions.length} questions)`
      : firstPrompt || "Asking question…";

  return {
    render(width: number): string[] {
      return wrapPrefixedLines(`${theme.fg("warning", "?")} `, theme.fg("muted", summary), width, "  ");
    },
    invalidate() {},
  };
}

export function renderQuestionResult(
  result: AgentToolResult<AskQuestionDetails>,
  options: ToolRenderResultOptions,
  theme: Theme,
  _context: QuestionRenderContext,
): Component {
  const details = result.details;
  if (!details) {
    const first = result.content[0];
    return new Text(first?.type === "text" ? first.text : "", 0, 0);
  }

  if (details.error) {
    const errorText = sanitizeDisplay(details.error);
    return {
      render(width: number): string[] {
        return wrapPrefixedLines(`${theme.fg("error", "✗")} `, theme.fg("error", errorText), width, "  ");
      },
      invalidate() {},
    };
  }

  if (details.cancelled) {
    return {
      render(width: number): string[] {
        return [truncateToWidth(theme.fg("muted", "⊘ Cancelled"), Math.max(1, width), "")];
      },
      invalidate() {},
    };
  }

  return {
    render(width: number): string[] {
      const safeWidth = Math.max(1, width);
      const lines: string[] = [];

      for (const item of details.answers) {
        const questionText = sanitizeDisplay(item.question);
        lines.push(...wrapPrefixedLines(`${theme.fg("warning", "?")} `, theme.fg("text", questionText), safeWidth, "  "));

        if (item.status === "skipped") {
          lines.push(...wrapPrefixedLines(`${theme.fg("muted", ">")} `, theme.fg("muted", "(skipped)"), safeWidth, "  "));
        } else {
          const answerText = sanitizeDisplay(formatAnswerSummary(item));
          lines.push(...wrapPrefixedLines(`${theme.fg("accent", ">")} `, theme.fg("accent", answerText), safeWidth, "  "));
        }

        if (options.expanded && item.options.length > 0) {
          for (let i = 0; i < item.options.length; i++) {
            const label = `${i + 1}. ${sanitizeDisplay(item.options[i])}`;
            lines.push(...wrapPrefixedLines("  ", theme.fg("dim", label), safeWidth, "    "));
          }
        }
      }

      return lines;
    },
    invalidate() {},
  };
}
