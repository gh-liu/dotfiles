import type {
  AskQuestionDetails,
  NormalizedQuestion,
  QuestionAnswer,
  QuestionInputItem,
  QuestionStatus,
} from "./types.ts";

export interface PromptState {
  readonly questions: readonly NormalizedQuestion[];
  readonly currentIndex: number;
  readonly cursors: readonly number[];
  readonly selectedIndices: readonly ReadonlySet<number>[];
  /** Committed custom write-in text per question (only updated on submit). */
  readonly customAnswers: readonly string[];
  /** Transient editor draft preserved across Esc / reopen without committing an answer. */
  readonly editorDrafts: readonly string[];
  readonly statuses: readonly QuestionStatus[];
  readonly editingWriteIn: boolean;
  readonly outcome?: { readonly kind: "submitted" | "cancelled" };
}

export type PromptAction =
  | { type: "move_up" }
  | { type: "move_down" }
  | { type: "prev_question" }
  | { type: "next_question" }
  | { type: "toggle_current" }
  | { type: "select_number"; digit: number }
  | { type: "confirm" }
  | { type: "submit_write_in"; text: string }
  | { type: "exit_write_in"; draft: string }
  | { type: "skip_question" }
  | { type: "cancel_all" };

export function normalizeQuestions(items: readonly QuestionInputItem[]): NormalizedQuestion[] {
  if (items.length === 0) {
    throw new Error("At least one question is required.");
  }
  return items.map((item, idx) => {
    const question = item.question.trim();
    if (!question) {
      throw new Error(`Question ${idx + 1} must not be empty.`);
    }
    const options = item.options.map((option) => option.trim()).filter(Boolean);
    if (options.length < 2) {
      throw new Error(`Question ${idx + 1} must provide at least two non-empty options.`);
    }
    return {
      question,
      options,
      multiSelect: item.multiSelect === true,
    };
  });
}

export function optionRowCount(question: NormalizedQuestion): number {
  return question.options.length + 1;
}

export function isWriteInRow(question: NormalizedQuestion, row: number): boolean {
  return row === question.options.length;
}

export function createPromptState(questions: readonly NormalizedQuestion[]): PromptState {
  return {
    questions,
    currentIndex: 0,
    cursors: questions.map(() => 0),
    selectedIndices: questions.map(() => new Set<number>()),
    customAnswers: questions.map(() => ""),
    editorDrafts: questions.map(() => ""),
    statuses: questions.map(() => "unanswered"),
    editingWriteIn: false,
  };
}

function replaceAt<T>(items: readonly T[], index: number, value: T): T[] {
  const next = items.slice();
  next[index] = value;
  return next;
}

function advanceOrSubmit(state: PromptState): PromptState {
  if (state.currentIndex < state.questions.length - 1) {
    return {
      ...state,
      currentIndex: state.currentIndex + 1,
      editingWriteIn: false,
    };
  }
  return {
    ...state,
    editingWriteIn: false,
    outcome: { kind: "submitted" },
  };
}

export function reducePromptState(state: PromptState, action: PromptAction): PromptState {
  if (state.outcome) return state;

  if (action.type === "cancel_all") {
    return {
      ...state,
      editingWriteIn: false,
      outcome: { kind: "cancelled" },
    };
  }

  const idx = state.currentIndex;
  const question = state.questions[idx];
  const rows = optionRowCount(question);
  const cursor = state.cursors[idx];

  if (state.editingWriteIn) {
    if (action.type === "exit_write_in") {
      return {
        ...state,
        editorDrafts: replaceAt(state.editorDrafts, idx, action.draft),
        editingWriteIn: false,
      };
    }
    if (action.type === "submit_write_in") {
      const trimmed = action.text.trim();
      if (!trimmed) {
        const nextAnswers = replaceAt(state.customAnswers, idx, "");
        const nextDrafts = replaceAt(state.editorDrafts, idx, "");
        const hasPreset = state.selectedIndices[idx].size > 0;
        const nextStatuses =
          !hasPreset && state.statuses[idx] === "answered"
            ? replaceAt(state.statuses, idx, "unanswered")
            : state.statuses;
        return {
          ...state,
          customAnswers: nextAnswers,
          editorDrafts: nextDrafts,
          statuses: nextStatuses,
          editingWriteIn: false,
        };
      }
      if (question.multiSelect) {
        return {
          ...state,
          customAnswers: replaceAt(state.customAnswers, idx, trimmed),
          editorDrafts: replaceAt(state.editorDrafts, idx, trimmed),
          statuses: replaceAt(state.statuses, idx, "answered"),
          editingWriteIn: false,
        };
      }
      return advanceOrSubmit({
        ...state,
        selectedIndices: replaceAt(state.selectedIndices, idx, new Set<number>()),
        customAnswers: replaceAt(state.customAnswers, idx, trimmed),
        editorDrafts: replaceAt(state.editorDrafts, idx, trimmed),
        statuses: replaceAt(state.statuses, idx, "answered"),
        editingWriteIn: false,
      });
    }
    return state;
  }

  switch (action.type) {
    case "move_up": {
      const nextCursor = (cursor - 1 + rows) % rows;
      return { ...state, cursors: replaceAt(state.cursors, idx, nextCursor) };
    }
    case "move_down": {
      const nextCursor = (cursor + 1) % rows;
      return { ...state, cursors: replaceAt(state.cursors, idx, nextCursor) };
    }
    case "prev_question": {
      if (idx === 0) return state;
      return { ...state, currentIndex: idx - 1 };
    }
    case "next_question": {
      if (idx >= state.questions.length - 1) return state;
      return { ...state, currentIndex: idx + 1 };
    }
    case "toggle_current": {
      if (!question.multiSelect) return state;
      if (isWriteInRow(question, cursor)) {
        return { ...state, editingWriteIn: true };
      }
      const nextSet = new Set(state.selectedIndices[idx]);
      if (nextSet.has(cursor)) nextSet.delete(cursor);
      else nextSet.add(cursor);
      const hasAny = nextSet.size > 0 || state.customAnswers[idx].trim().length > 0;
      return {
        ...state,
        selectedIndices: replaceAt(state.selectedIndices, idx, nextSet),
        statuses: replaceAt(state.statuses, idx, hasAny ? "answered" : "unanswered"),
      };
    }
    case "select_number": {
      const row = action.digit - 1;
      if (row < 0 || row >= rows) return state;
      const withCursor: PromptState = {
        ...state,
        cursors: replaceAt(state.cursors, idx, row),
      };
      if (isWriteInRow(question, row)) {
        return { ...withCursor, editingWriteIn: true };
      }
      if (question.multiSelect) {
        return reducePromptState(withCursor, { type: "toggle_current" });
      }
      return advanceOrSubmit({
        ...withCursor,
        selectedIndices: replaceAt(state.selectedIndices, idx, new Set([row])),
        customAnswers: replaceAt(state.customAnswers, idx, ""),
        editorDrafts: replaceAt(state.editorDrafts, idx, ""),
        statuses: replaceAt(state.statuses, idx, "answered"),
      });
    }
    case "confirm": {
      if (isWriteInRow(question, cursor)) {
        if (!question.multiSelect || !state.customAnswers[idx].trim()) {
          return { ...state, editingWriteIn: true };
        }
        return advanceOrSubmit({
          ...state,
          statuses: replaceAt(state.statuses, idx, "answered"),
        });
      }
      if (question.multiSelect) {
        const currentSet = state.selectedIndices[idx];
        const hasCustom = state.customAnswers[idx].trim().length > 0;
        const nextSet = currentSet.size === 0 && !hasCustom ? new Set([cursor]) : currentSet;
        return advanceOrSubmit({
          ...state,
          selectedIndices: replaceAt(state.selectedIndices, idx, nextSet),
          statuses: replaceAt(state.statuses, idx, "answered"),
        });
      }
      return advanceOrSubmit({
        ...state,
        selectedIndices: replaceAt(state.selectedIndices, idx, new Set([cursor])),
        customAnswers: replaceAt(state.customAnswers, idx, ""),
        editorDrafts: replaceAt(state.editorDrafts, idx, ""),
        statuses: replaceAt(state.statuses, idx, "answered"),
      });
    }
    case "skip_question": {
      return advanceOrSubmit({
        ...state,
        selectedIndices: replaceAt(state.selectedIndices, idx, new Set<number>()),
        customAnswers: replaceAt(state.customAnswers, idx, ""),
        editorDrafts: replaceAt(state.editorDrafts, idx, ""),
        statuses: replaceAt(state.statuses, idx, "skipped"),
      });
    }
    case "submit_write_in":
    case "exit_write_in":
      return state;
  }
}

export function buildDetails(state: PromptState): AskQuestionDetails {
  if (state.outcome?.kind === "cancelled") {
    return { cancelled: true, answers: [] };
  }
  const answers: QuestionAnswer[] = state.questions.map((question, idx) => {
    const selected = Array.from(state.selectedIndices[idx])
      .sort((a, b) => a - b)
      .map((optionIdx) => question.options[optionIdx])
      .filter((option): option is string => option !== undefined);
    const customText = state.customAnswers[idx].trim() || undefined;
    const isSkipped = state.statuses[idx] !== "answered" || (selected.length === 0 && !customText);
    return {
      question: question.question,
      options: [...question.options],
      multiSelect: question.multiSelect,
      status: isSkipped ? "skipped" : "answered",
      selected: isSkipped ? [] : selected,
      ...(!isSkipped && customText ? { customText } : {}),
    };
  });
  return { cancelled: false, answers };
}
