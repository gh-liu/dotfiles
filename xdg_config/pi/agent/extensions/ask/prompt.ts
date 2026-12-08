import type { ExtensionToolContext, KeybindingsManager, Theme } from "@earendil-works/pi-coding-agent";
import {
  Editor,
  Key,
  matchesKey,
  parseKey,
  truncateToWidth,
  type Component,
  type EditorTheme,
  type Focusable,
  type TUI,
} from "@earendil-works/pi-tui";
import { sanitizeDisplay, wrapPrefixedLines } from "./render.ts";
import {
  buildDetails,
  createPromptState,
  isWriteInRow,
  reducePromptState,
  type PromptAction,
  type PromptState,
} from "./state.ts";
import type { AskQuestionDetails, NormalizedQuestion } from "./types.ts";

export interface QuestionPromptComponent extends Component, Focusable {
  handleInput(data: string): void;
  dispose(): void;
}

const WRITE_IN_LABEL = "Write-in...";

function makeEditorTheme(theme: Theme): EditorTheme {
  return {
    borderColor: (text) => theme.fg("accent", text),
    selectList: {
      selectedPrefix: (text) => theme.fg("accent", text),
      selectedText: (text) => theme.fg("accent", text),
      description: (text) => theme.fg("muted", text),
      scrollInfo: (text) => theme.fg("dim", text),
      noMatch: (text) => theme.fg("warning", text),
    },
  };
}

function windowOptionBlocks(
  blocks: readonly (readonly string[])[],
  cursor: number,
  maxLines: number,
): { start: number; end: number } {
  const totalLines = blocks.reduce((sum, block) => sum + block.length, 0);
  if (totalLines <= maxLines) return { start: 0, end: blocks.length };

  // Reserve 2 lines when indicators may appear so the focused option always stays in view.
  const budget = Math.max(1, maxLines - 2);
  let start = cursor;
  let end = cursor + 1;
  let used = blocks[cursor]?.length ?? 1;

  while (start > 0 || end < blocks.length) {
    let grew = false;
    if (end < blocks.length && used + blocks[end].length <= budget) {
      used += blocks[end].length;
      end++;
      grew = true;
    }
    if (start > 0 && used + blocks[start - 1].length <= budget) {
      start--;
      used += blocks[start].length;
      grew = true;
    }
    if (!grew) break;
  }

  return { start, end };
}

function renderFooterHints(state: PromptState, theme: Theme): string {
  if (state.editingWriteIn) {
    return theme.fg("dim", "enter Submit   shift+enter Newline   esc Back   ctrl+c Cancel");
  }

  const parts: string[] = [theme.fg("dim", "↑/↓ Navigate")];
  const total = state.questions.length;
  if (total > 1) {
    const canBack = state.currentIndex > 0;
    const canNext = state.currentIndex < total - 1;
    parts.push(theme.fg(canBack ? "muted" : "dim", "← Back"));
    parts.push(theme.fg(canNext ? "muted" : "dim", "→ Next"));
  }

  const question = state.questions[state.currentIndex];
  if (question.multiSelect) {
    parts.push(theme.fg("dim", "space Toggle"));
    parts.push(theme.fg("dim", "enter Confirm"));
  } else {
    parts.push(theme.fg("dim", "enter Select"));
  }
  parts.push(theme.fg("dim", "esc Skip"));
  parts.push(theme.fg("dim", "ctrl+c Cancel"));
  return parts.join("   ");
}

export function createQuestionComponent(
  questions: readonly NormalizedQuestion[],
  tui: TUI,
  theme: Theme,
  keybindings: KeybindingsManager,
  done: (result: AskQuestionDetails) => void,
  signal?: AbortSignal,
): QuestionPromptComponent {
  let state = createPromptState(questions);
  let focused = false;
  let finished = false;
  let cachedWidth: number | undefined;
  let cachedLines: string[] | undefined;

  const editor = new Editor(tui, makeEditorTheme(theme));

  const syncEditorFocus = () => {
    editor.focused = focused && state.editingWriteIn;
  };

  const invalidate = () => {
    cachedWidth = undefined;
    cachedLines = undefined;
    editor.invalidate();
  };

  const refresh = () => {
    invalidate();
    tui.requestRender();
  };

  const onAbort = () => {
    finish({ cancelled: true, answers: [] });
  };

  const cleanup = () => {
    signal?.removeEventListener("abort", onAbort);
    editor.focused = false;
  };

  const finish = (result: AskQuestionDetails) => {
    if (finished) return;
    finished = true;
    cleanup();
    done(result);
  };

  const applyAction = (action: PromptAction) => {
    const wasEditing = state.editingWriteIn;
    const next = reducePromptState(state, action);
    if (next === state) return;
    state = next;

    if (state.outcome) {
      finish(buildDetails(state));
      return;
    }

    if (!wasEditing && state.editingWriteIn) {
      editor.setText(state.editorDrafts[state.currentIndex] || state.customAnswers[state.currentIndex] || "");
    }
    syncEditorFocus();
    refresh();
  };

  let handledEditorSubmit = false;
  editor.onSubmit = (value) => {
    handledEditorSubmit = true;
    applyAction({ type: "submit_write_in", text: value });
  };

  if (signal?.aborted) {
    queueMicrotask(onAbort);
  } else {
    signal?.addEventListener("abort", onAbort, { once: true });
  }

  function handleInput(data: string): void {
    if (finished) return;

    if (matchesKey(data, Key.ctrl("c"))) {
      applyAction({ type: "cancel_all" });
      return;
    }

    if (state.editingWriteIn) {
      if (matchesKey(data, Key.escape)) {
        applyAction({ type: "exit_write_in", draft: editor.getExpandedText() });
        return;
      }
      handledEditorSubmit = false;
      editor.handleInput(data);
      if (!finished && !handledEditorSubmit) {
        refresh();
      }
      return;
    }

    if (keybindings.matches(data, "tui.select.up") || matchesKey(data, Key.up)) {
      applyAction({ type: "move_up" });
      return;
    }
    if (keybindings.matches(data, "tui.select.down") || matchesKey(data, Key.down)) {
      applyAction({ type: "move_down" });
      return;
    }

    if (state.questions.length > 1) {
      if (matchesKey(data, Key.left) || matchesKey(data, Key.shift("tab"))) {
        applyAction({ type: "prev_question" });
        return;
      }
      if (matchesKey(data, Key.right) || matchesKey(data, Key.tab)) {
        applyAction({ type: "next_question" });
        return;
      }
    }

    if (matchesKey(data, Key.space)) {
      applyAction({ type: "toggle_current" });
      return;
    }

    const parsedKey = parseKey(data);
    if (parsedKey && /^[1-9]$/.test(parsedKey)) {
      applyAction({ type: "select_number", digit: Number(parsedKey) });
      return;
    }

    if (matchesKey(data, Key.enter)) {
      applyAction({ type: "confirm" });
      return;
    }

    if (matchesKey(data, Key.escape)) {
      applyAction({ type: "skip_question" });
    }
  }

  function render(width: number): string[] {
    const safeWidth = Math.max(1, width);
    if (cachedLines && cachedWidth === safeWidth) {
      return cachedLines;
    }

    const idx = state.currentIndex;
    const total = state.questions.length;
    const question = state.questions[idx];
    const cursor = state.cursors[idx];
    const selectedSet = state.selectedIndices[idx];
    const customAnswer = state.customAnswers[idx].trim();

    // Build fixed header, optional editor section, and footer first to measure exact viewport overhead.
    const headerLines: string[] = [
      truncateToWidth(theme.fg("warning", theme.bold("Question")), safeWidth, ""),
      theme.fg("borderMuted", "─".repeat(safeWidth)),
      "",
    ];
    const promptHeading =
      total > 1
        ? `Question ${idx + 1}/${total}: ${sanitizeDisplay(question.question)}`
        : sanitizeDisplay(question.question);
    headerLines.push(...wrapPrefixedLines("", theme.fg("text", theme.bold(promptHeading)), safeWidth, ""));
    if (question.multiSelect) {
      const selectedCount = selectedSet.size + (customAnswer.length > 0 ? 1 : 0);
      const multiSelectHint =
        selectedCount > 0
          ? `Select all that apply (${selectedCount} selected)`
          : "Select all that apply";
      headerLines.push(...wrapPrefixedLines("", theme.fg("muted", multiSelectHint), safeWidth, ""));
    }
    headerLines.push("");

    const editorSectionLines: string[] = [];
    if (state.editingWriteIn) {
      editorSectionLines.push("");
      editorSectionLines.push(truncateToWidth(theme.fg("muted", "Your answer:"), safeWidth, ""));
      const editorWidth = Math.max(1, safeWidth - 2);
      for (const editorLine of editor.render(editorWidth)) {
        editorSectionLines.push(truncateToWidth(` ${editorLine}`, safeWidth, ""));
      }
    }

    const footerSectionLines: string[] = [
      "",
      ...wrapPrefixedLines("", renderFooterHints(state, theme), safeWidth, ""),
    ];

    // Render all option rows (preset choices + auto-appended Write-in...).
    const rowCount = question.options.length + 1;
    const optionBlocks: string[][] = [];

    for (let row = 0; row < rowCount; row++) {
      const isFocused = row === cursor;
      const writeIn = isWriteInRow(question, row);
      const isChecked = writeIn ? customAnswer.length > 0 : selectedSet.has(row);

      const pointer = isFocused ? theme.fg("accent", "> ") : "  ";
      const checkbox = question.multiSelect
        ? `${theme.fg(isChecked ? "accent" : "muted", isChecked ? "[x]" : "[ ]")} `
        : "";
      const prefix = `${pointer}${checkbox}`;

      let label: string;
      if (writeIn) {
        if (customAnswer) {
          label = `${row + 1}. Write-in: ${sanitizeDisplay(customAnswer)}`;
        } else {
          label = `${row + 1}. ${WRITE_IN_LABEL}`;
        }
      } else {
        const previouslyPicked = !question.multiSelect && isChecked && state.statuses[idx] === "answered";
        label = `${row + 1}. ${sanitizeDisplay(question.options[row])}${previouslyPicked ? " ✓" : ""}`;
      }

      const textColor = isFocused || (writeIn && state.editingWriteIn) ? "accent" : "text";
      optionBlocks.push(wrapPrefixedLines(prefix, theme.fg(textColor, label), safeWidth));
    }

    const terminalRows = tui.terminal?.rows ?? 24;
    const overhead = headerLines.length + editorSectionLines.length + footerSectionLines.length;
    const maxOptionLines = Math.max(3, terminalRows - overhead);
    const { start, end } = windowOptionBlocks(optionBlocks, cursor, maxOptionLines);

    const lines: string[] = [...headerLines];
    if (start > 0) {
      lines.push(truncateToWidth(theme.fg("dim", `  ↑ ${start} more`), safeWidth, ""));
    }
    for (let i = start; i < end; i++) {
      lines.push(...optionBlocks[i]);
    }
    if (end < optionBlocks.length) {
      lines.push(truncateToWidth(theme.fg("dim", `  ↓ ${optionBlocks.length - end} more`), safeWidth, ""));
    }
    lines.push(...editorSectionLines, ...footerSectionLines);

    cachedWidth = safeWidth;
    cachedLines = lines;
    return lines;
  }

  return {
    get focused(): boolean {
      return focused;
    },
    set focused(value: boolean) {
      if (focused === value) return;
      focused = value;
      syncEditorFocus();
      invalidate();
    },
    render,
    handleInput,
    invalidate,
    dispose: cleanup,
  };
}

export async function runQuestionPrompt(
  questions: readonly NormalizedQuestion[],
  ctx: ExtensionToolContext,
  signal?: AbortSignal,
): Promise<AskQuestionDetails> {
  if (signal?.aborted) {
    return { cancelled: true, answers: [] };
  }

  const blockedMessage = truncateToWidth(sanitizeDisplay(questions[0].question), 80, "…");
  const result = await ctx.ui.custom<AskQuestionDetails>(
    (tui, theme, keybindings, done) =>
      createQuestionComponent(questions, tui, theme, keybindings, done, signal),
    {
      blocked: {
        kind: "question",
        message: blockedMessage,
      },
    },
  );

  return result ?? { cancelled: true, answers: [] };
}
