import { fileURLToPath } from "node:url";
import { describe, expect, test, vi } from "vitest";
import type {
  ExtensionAPI,
  ExtensionToolContext,
  KeybindingsManager,
  Theme,
} from "@earendil-works/pi-coding-agent";
import { CURSOR_MARKER, isFocusable, visibleWidth, type TUI } from "@earendil-works/pi-tui";
import askExtension, { askQuestion, formatAnswersForModel } from "./index.ts";
import { createQuestionComponent, runQuestionPrompt } from "./prompt.ts";
import { renderQuestionCall, renderQuestionResult } from "./render.ts";
import { buildDetails, createPromptState, normalizeQuestions, reducePromptState } from "./state.ts";
import type { AskQuestionDetails, AskQuestionParams, NormalizedQuestion } from "./types.ts";

const stripAnsi = (text: string) =>
  text.replace(/\x1b\[[0-9;?]*[ -/]*[@-~]/g, "").replaceAll(CURSOR_MARKER, "");

function createMockTheme(): Theme {
  return {
    fg: (_color: string, text: string) => text,
    bg: (_color: string, text: string) => text,
    bold: (text: string) => text,
    italic: (text: string) => text,
    underline: (text: string) => text,
    dim: (text: string) => text,
  } as unknown as Theme;
}

function createMockTui(rows = 30): { tui: TUI; requestRender: ReturnType<typeof vi.fn> } {
  const requestRender = vi.fn();
  const tui = {
    requestRender,
    terminal: { rows, columns: 80 },
  } as unknown as TUI;
  return { tui, requestRender };
}

function createMockKeybindings(): KeybindingsManager {
  return {
    matches(data: string, action: string) {
      if (action === "tui.select.up") return data === "\x1b[A" || data === "\x10"; // up or ctrl+p
      if (action === "tui.select.down") return data === "\x1b[B" || data === "\x0e"; // down or ctrl+n
      return false;
    },
  } as unknown as KeybindingsManager;
}

function sampleQuestions(): NormalizedQuestion[] {
  return [
    {
      question: "Which storage layer should we use?",
      options: ["(Recommended) SQLite", "PostgreSQL"],
      multiSelect: false,
    },
    {
      question: "Which checks should run in CI?",
      options: ["Typecheck", "Unit tests", "Lint"],
      multiSelect: true,
    },
    {
      question: "Should we keep backward compatibility?",
      options: ["(Recommended) Yes", "No"],
      multiSelect: false,
    },
  ];
}

describe("tool definition and registration", () => {
  test("registers ask_question with model-only exposure, sequential execution, self shell, and progressive disclosure", () => {
    const registerTool = vi.fn();
    const handlers = new Map<string, (event: unknown, ctx: { mode: string }) => void>();
    const on = vi.fn((event: string, handler: (event: unknown, ctx: { mode: string }) => void) => {
      handlers.set(event, handler);
      return () => handlers.delete(event);
    });
    const getActiveTools = vi.fn(() => ["read", "ask_question"]);
    const setActiveTools = vi.fn();
    askExtension({ registerTool, on, getActiveTools, setActiveTools } as unknown as ExtensionAPI);
    expect(registerTool).toHaveBeenCalledWith(askQuestion);
    expect(on).toHaveBeenCalledWith("session_start", expect.any(Function));

    const onSessionStart = handlers.get("session_start")!;
    onSessionStart({ type: "session_start", reason: "startup" }, { mode: "tui" });
    expect(setActiveTools).not.toHaveBeenCalled();

    onSessionStart({ type: "session_start", reason: "startup" }, { mode: "print" });
    expect(setActiveTools).toHaveBeenCalledWith(["read"]);

    setActiveTools.mockClear();
    onSessionStart({ type: "session_start", reason: "startup" }, { mode: "rpc" });
    expect(setActiveTools).toHaveBeenCalledWith(["read"]);

    setActiveTools.mockClear();
    getActiveTools.mockReturnValueOnce(["read"]);
    onSessionStart({ type: "session_start", reason: "startup" }, { mode: "json" });
    expect(setActiveTools).not.toHaveBeenCalled();

    const readmePath = fileURLToPath(new URL("./README.md", import.meta.url));
    expect(askQuestion.name).toBe("ask_question");
    expect(askQuestion.exposure).toBe("model-only");
    expect(askQuestion.executionMode).toBe("sequential");
    expect(askQuestion.renderShell).toBe("self");
    expect(askQuestion.promptSnippet).toContain("structured questions");
    expect(askQuestion.promptSnippet).not.toContain("single-select");
    expect(askQuestion.promptSnippet).not.toContain("multi-select");
    expect(askQuestion.promptGuidelines).toHaveLength(3);
    expect(askQuestion.promptGuidelines?.every((rule) => rule.includes("ask_question"))).toBe(true);
    expect(askQuestion.promptGuidelines?.[1]).toContain("objective engineering evidence");
    expect(askQuestion.promptGuidelines?.[1]).not.toContain("classifier");
    expect(askQuestion.promptGuidelines?.[1]).not.toContain("codemode");
    expect(askQuestion.promptGuidelines?.[2]).toContain("multiSelect");
    expect(askQuestion.promptGuidelines?.[2]).toContain("select all that apply");
    expect(askQuestion.description).toContain(readmePath);
    expect(askQuestion.description).not.toMatch(/before first use/i);
    expect(askQuestion.description.replace(readmePath, "").length).toBeGreaterThanOrEqual(200);
    expect(askQuestion.description.replace(readmePath, "").length).toBeLessThanOrEqual(400);
  });

  test("normalizes questions and rejects empty inputs", () => {
    expect(
      normalizeQuestions([
        { question: "  Pick one?  ", options: ["  A ", " B  "] },
      ]),
    ).toEqual([{ question: "Pick one?", options: ["A", "B"], multiSelect: false }]);

    expect(() => normalizeQuestions([])).toThrow(/At least one question/);
    expect(() => normalizeQuestions([{ question: "   ", options: ["A", "B"] }])).toThrow(/must not be empty/);
    expect(() => normalizeQuestions([{ question: "Q", options: ["Only one", "  "] }])).toThrow(/at least two/);
  });
});

describe("pure prompt state machine", () => {
  test("wraps cursor navigation and supports single-select quick numbers and revisit", () => {
    let state = createPromptState(sampleQuestions());
    // Move up from 0 wraps to Write-in row (index 2).
    state = reducePromptState(state, { type: "move_up" });
    expect(state.cursors[0]).toBe(2);
    state = reducePromptState(state, { type: "move_down" });
    expect(state.cursors[0]).toBe(0);

    // Quick-select option 2 advances to question 2.
    state = reducePromptState(state, { type: "select_number", digit: 2 });
    expect(state.currentIndex).toBe(1);
    expect(Array.from(state.selectedIndices[0])).toEqual([1]);

    // Going back restores previous selection and cursor on question 1.
    state = reducePromptState(state, { type: "prev_question" });
    expect(state.currentIndex).toBe(0);
    expect(state.cursors[0]).toBe(1);
    expect(state.statuses[0]).toBe("answered");

    // Re-confirm option 1 updates answer and advances.
    state = reducePromptState(state, { type: "select_number", digit: 1 });
    expect(state.currentIndex).toBe(1);
    expect(Array.from(state.selectedIndices[0])).toEqual([0]);
  });

  test("supports multi-select checkboxes combined with additive write-in text", () => {
    let state = createPromptState([sampleQuestions()[1]]);
    // Toggle option 1 and option 3.
    state = reducePromptState(state, { type: "toggle_current" });
    state = reducePromptState(state, { type: "select_number", digit: 3 });
    expect(Array.from(state.selectedIndices[0])).toEqual([0, 2]);

    // Open Write-in via row 4, exit with Esc preserving draft, then submit text.
    state = reducePromptState(state, { type: "select_number", digit: 4 });
    expect(state.editingWriteIn).toBe(true);
    state = reducePromptState(state, { type: "exit_write_in", draft: "E2E smoke" });
    expect(state.editingWriteIn).toBe(false);
    expect(state.editorDrafts[0]).toBe("E2E smoke");
    expect(state.customAnswers[0]).toBe("");

    state = reducePromptState(state, { type: "toggle_current" }); // cursor is on Write-in row
    expect(state.editingWriteIn).toBe(true);
    state = reducePromptState(state, { type: "submit_write_in", text: "E2E smoke test" });
    expect(state.editingWriteIn).toBe(false);
    expect(state.outcome).toBeUndefined(); // stays on multi-select so user can confirm combined set

    // Pressing Enter confirms the combined preset + write-in selection.
    state = reducePromptState(state, { type: "confirm" });
    expect(state.outcome).toEqual({ kind: "submitted" });

    const details = buildDetails(state);
    expect(details).toEqual({
      cancelled: false,
      answers: [
        {
          question: "Which checks should run in CI?",
          options: ["Typecheck", "Unit tests", "Lint"],
          multiSelect: true,
          status: "answered",
          selected: ["Typecheck", "Lint"],
          customText: "E2E smoke test",
        },
      ],
    });
  });

  test("handles Esc skip per question and Ctrl+C cancel all", () => {
    let state = createPromptState(sampleQuestions());
    state = reducePromptState(state, { type: "confirm" }); // Q1 answered
    state = reducePromptState(state, { type: "skip_question" }); // Q2 skipped
    state = reducePromptState(state, { type: "skip_question" }); // Q3 skipped -> finishes
    expect(state.outcome).toEqual({ kind: "submitted" });

    const details = buildDetails(state);
    expect(details.cancelled).toBe(false);
    expect(details.answers.map((a) => a.status)).toEqual(["answered", "skipped", "skipped"]);

    const cancelled = reducePromptState(createPromptState(sampleQuestions()), { type: "cancel_all" });
    expect(buildDetails(cancelled)).toEqual({ cancelled: true, answers: [] });
  });

  test("empty write-in submit returns to options without advancing", () => {
    let state = createPromptState([sampleQuestions()[0]]);
    state = reducePromptState(state, { type: "select_number", digit: 3 });
    expect(state.editingWriteIn).toBe(true);
    state = reducePromptState(state, { type: "submit_write_in", text: "   " });
    expect(state.editingWriteIn).toBe(false);
    expect(state.outcome).toBeUndefined();
  });

  test("abandoned write-in draft after Esc never leaks into final answers", () => {
    // Case 1: unanswered Q1 -> open write-in -> Esc with draft -> move to Q2 -> submit Q2.
    let s1 = createPromptState(sampleQuestions().slice(0, 2));
    s1 = reducePromptState(s1, { type: "select_number", digit: 3 });
    s1 = reducePromptState(s1, { type: "exit_write_in", draft: "abandoned draft" });
    s1 = reducePromptState(s1, { type: "next_question" });
    s1 = reducePromptState(s1, { type: "confirm" });
    expect(s1.outcome).toEqual({ kind: "submitted" });
    const d1 = buildDetails(s1);
    expect(d1.answers[0]).toMatchObject({ status: "skipped", selected: [] });
    expect(d1.answers[0].customText).toBeUndefined();

    // Case 2: single-select Q1 answered with option 1 -> revisit -> open write-in -> Esc with draft -> finish Q2.
    let s2 = createPromptState(sampleQuestions().slice(0, 2));
    s2 = reducePromptState(s2, { type: "select_number", digit: 1 });
    s2 = reducePromptState(s2, { type: "prev_question" });
    s2 = reducePromptState(s2, { type: "select_number", digit: 3 });
    s2 = reducePromptState(s2, { type: "exit_write_in", draft: "second thoughts" });
    s2 = reducePromptState(s2, { type: "next_question" });
    s2 = reducePromptState(s2, { type: "confirm" });
    const d2 = buildDetails(s2);
    expect(d2.answers[0]).toMatchObject({
      status: "answered",
      selected: ["(Recommended) SQLite"],
    });
    expect(d2.answers[0].customText).toBeUndefined();
  });
});

describe("inline TUI prompt component", () => {
  test("implements Focusable and propagates focus to inner Editor for CJK IME cursor", () => {
    const { tui } = createMockTui();
    const done = vi.fn();
    const component = createQuestionComponent(
      [sampleQuestions()[0]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      done,
    );

    expect(isFocusable(component)).toBe(true);
    component.focused = true;

    // In list mode, editor is closed so no hardware cursor marker is emitted.
    expect(component.render(80).join("\n")).not.toContain(CURSOR_MARKER);

    // Enter Write-in... (option 3) -> inner Editor becomes focused and emits CURSOR_MARKER.
    component.handleInput("3");
    expect(component.render(80).join("\n")).toContain(CURSOR_MARKER);

    // Unfocusing parent removes CURSOR_MARKER from inner Editor.
    component.focused = false;
    expect(component.render(80).join("\n")).not.toContain(CURSOR_MARKER);

    // Refocus, type text, submit with Enter; no extra render should be requested after done().
    component.focused = true;
    component.handleInput("自定义方案");
    const rendersBeforeSubmit = (tui.requestRender as ReturnType<typeof vi.fn>).mock.calls.length;
    component.handleInput("\r");

    expect(done).toHaveBeenCalledWith({
      cancelled: false,
      answers: [
        {
          question: "Which storage layer should we use?",
          options: ["(Recommended) SQLite", "PostgreSQL"],
          multiSelect: false,
          status: "answered",
          selected: [],
          customText: "自定义方案",
        },
      ],
    });
    expect((tui.requestRender as ReturnType<typeof vi.fn>).mock.calls.length).toBe(rendersBeforeSubmit);
  });

  test("supports Kitty CSI-u digit sequences for quick-select", () => {
    const { tui } = createMockTui();
    const done = vi.fn();
    const component = createQuestionComponent(
      [sampleQuestions()[0]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      done,
    );

    // CSI-u encoding for '2' (codepoint 50)
    component.handleInput("\x1b[50u");
    expect(done).toHaveBeenCalledWith({
      cancelled: false,
      answers: [
        {
          question: "Which storage layer should we use?",
          options: ["(Recommended) SQLite", "PostgreSQL"],
          multiSelect: false,
          status: "answered",
          selected: ["PostgreSQL"],
        },
      ],
    });
  });

  test("honors ctrl+p / ctrl+n keybindings and cancels on Ctrl+C in both list and editor modes", () => {
    const { tui } = createMockTui();
    const doneList = vi.fn();
    const listComp = createQuestionComponent(
      [sampleQuestions()[0]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      doneList,
    );

    // ctrl+n moves down from option 1 to option 2, ctrl+p moves back up to option 1.
    listComp.handleInput("\x0e");
    expect(stripAnsi(listComp.render(80).join("\n"))).toContain("> 2. PostgreSQL");
    listComp.handleInput("\x10");
    expect(stripAnsi(listComp.render(80).join("\n"))).toContain("> 1. (Recommended) SQLite");

    // Ctrl+C cancels cleanly.
    listComp.handleInput("\x03");
    expect(doneList).toHaveBeenCalledWith({ cancelled: true, answers: [] });

    // Ctrl+C while inside Write-in editor also cancels cleanly.
    const doneEdit = vi.fn();
    const editComp = createQuestionComponent(
      [sampleQuestions()[0]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      doneEdit,
    );
    editComp.handleInput("3");
    editComp.handleInput("partial");
    editComp.handleInput("\x03");
    expect(doneEdit).toHaveBeenCalledWith({ cancelled: true, answers: [] });
  });

  test("aborts cleanly on AbortSignal and removes listener on dispose", () => {
    const { tui } = createMockTui();
    const controller = new AbortController();
    const done = vi.fn();
    const component = createQuestionComponent(
      [sampleQuestions()[0]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      done,
      controller.signal,
    );

    controller.abort();
    expect(done).toHaveBeenCalledTimes(1);
    expect(done).toHaveBeenCalledWith({ cancelled: true, answers: [] });

    // Dispose on a separate active instance prevents later abort from calling done.
    const controller2 = new AbortController();
    const done2 = vi.fn();
    const component2 = createQuestionComponent(
      [sampleQuestions()[0]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      done2,
      controller2.signal,
    );
    component2.dispose();
    controller2.abort();
    expect(done2).not.toHaveBeenCalled();
  });

  test("wraps narrow CJK lines within width and windows long option lists on small terminals", () => {
    const { tui } = createMockTui(12);
    const longQuestions: NormalizedQuestion[] = [
      {
        question: "autoCompact 状态读取是否改用 Pi 1.7.0 的 pi.getSettings() 并移除 fs.watch？",
        options: [
          "(Recommended) 改用 pi.getSettings()，移除 SettingsManager.create 与 fs.watch",
          "保留 fs.watch + SettingsManager.create（保持外部编辑实时刷新）",
          "选项三：补充兼容层",
          "选项四：延迟加载",
          "选项五：缓存结果",
          "选项六：手动刷新",
        ],
        multiSelect: false,
      },
    ];
    const component = createQuestionComponent(
      longQuestions,
      tui,
      createMockTheme(),
      createMockKeybindings(),
      vi.fn(),
    );

    const lines = component.render(40);
    for (const line of lines) {
      expect(visibleWidth(line)).toBeLessThanOrEqual(40);
    }
    const plain = stripAnsi(lines.join("\n"));
    expect(plain).toContain("Question");
    expect(plain).toContain("↓");
    expect(plain).toContain("esc Skip");
  });

  test("multi-select prompt renders hint, checkboxes, live selected count, and confirms with write-in", () => {
    const { tui } = createMockTui();
    const done = vi.fn();
    const component = createQuestionComponent(
      [sampleQuestions()[1]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      done,
    );

    const initial = stripAnsi(component.render(80).join("\n"));
    expect(initial).toContain("Select all that apply");
    expect(initial).not.toContain("selected)");
    expect(initial).toContain("> [ ] 1. Typecheck");
    expect(initial).toContain("  [ ] 2. Unit tests");
    expect(initial).toContain("  [ ] 3. Lint");
    expect(initial).toContain("  [ ] 4. Write-in...");
    expect(initial).toContain("space Toggle");
    expect(initial).toContain("enter Confirm");

    // Toggle row 1 with Space -> (1 selected).
    component.handleInput(" ");
    const afterSpace = stripAnsi(component.render(80).join("\n"));
    expect(afterSpace).toContain("> [x] 1. Typecheck");
    expect(afterSpace).toContain("(1 selected)");

    // Toggle row 3 with digit key -> (2 selected).
    component.handleInput("3");
    const afterDigit = stripAnsi(component.render(80).join("\n"));
    expect(afterDigit).toContain("  [x] 1. Typecheck");
    expect(afterDigit).toContain("> [x] 3. Lint");
    expect(afterDigit).toContain("(2 selected)");

    // Open Write-in via digit 4, type custom text, submit write-in -> stays on list with (3 selected).
    component.handleInput("4");
    component.handleInput("E2E smoke");
    component.handleInput("\r");
    expect(done).not.toHaveBeenCalled();

    const afterWriteIn = stripAnsi(component.render(80).join("\n"));
    expect(afterWriteIn).toContain("> [x] 4. Write-in: E2E smoke");
    expect(afterWriteIn).toContain("(3 selected)");

    // Pressing Enter confirms all checked preset options + write-in text.
    component.handleInput("\r");
    expect(done).toHaveBeenCalledWith({
      cancelled: false,
      answers: [
        {
          question: "Which checks should run in CI?",
          options: ["Typecheck", "Unit tests", "Lint"],
          multiSelect: true,
          status: "answered",
          selected: ["Typecheck", "Lint"],
          customText: "E2E smoke",
        },
      ],
    });
  });

  test("multi-select confirms the focused option when Enter is pressed with nothing toggled", () => {
    const { tui } = createMockTui();
    const done = vi.fn();
    const component = createQuestionComponent(
      [sampleQuestions()[1]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      done,
    );

    component.handleInput("\x1b[B"); // move to option 2 (Unit tests)
    component.handleInput("\r");
    expect(done).toHaveBeenCalledWith({
      cancelled: false,
      answers: [
        {
          question: "Which checks should run in CI?",
          options: ["Typecheck", "Unit tests", "Lint"],
          multiSelect: true,
          status: "answered",
          selected: ["Unit tests"],
        },
      ],
    });
  });

  test("single-select prompt omits checkboxes and multi-select hint", () => {
    const { tui } = createMockTui();
    const component = createQuestionComponent(
      [sampleQuestions()[0]],
      tui,
      createMockTheme(),
      createMockKeybindings(),
      vi.fn(),
    );

    const rendered = stripAnsi(component.render(80).join("\n"));
    expect(rendered).toContain("> 1. (Recommended) SQLite");
    expect(rendered).toContain("  2. PostgreSQL");
    expect(rendered).toContain("  3. Write-in...");
    expect(rendered).not.toContain("[ ]");
    expect(rendered).not.toContain("[x]");
    expect(rendered).not.toContain("Select all that apply");
    expect(rendered).not.toContain("selected)");
  });

  test("runQuestionPrompt passes blocked metadata to ctx.ui.custom", async () => {
    const custom = vi.fn(async (_factory, _options) => ({ cancelled: true, answers: [] }) as AskQuestionDetails);
    const ctx = { mode: "tui", ui: { custom } } as unknown as ExtensionToolContext;

    await runQuestionPrompt([sampleQuestions()[0]], ctx);
    expect(custom).toHaveBeenCalledTimes(1);
    expect(custom.mock.calls[0][1]).toEqual({
      blocked: {
        kind: "question",
        message: "Which storage layer should we use?",
      },
    });
  });
});

describe("transcript playback renderer and tool execution", () => {
  test("renderCall shows pending summary when partial and returns empty lines when settled (live & replay)", () => {
    const theme = createMockTheme();
    const args: AskQuestionParams = {
      questions: [{ question: "Target directory?", options: ["ask/", "question/"] }],
    };

    const pendingLines = renderQuestionCall(args, theme, { isPartial: true }).render(60);
    expect(stripAnsi(pendingLines.join("\n"))).toContain("? Target directory?");

    // Partial/empty streaming args render safely.
    const emptyPartial = renderQuestionCall({}, theme, { isPartial: true }).render(60);
    expect(stripAnsi(emptyPartial.join("\n"))).toContain("? Asking question…");

    // Replay on /resume has isPartial: false.
    expect(renderQuestionCall(args, theme, { isPartial: false }).render(60)).toEqual([]);
  });

  test("renderResult renders frameless ? / > lines, wraps cleanly, and reveals options when expanded", () => {
    const theme = createMockTheme();
    const details: AskQuestionDetails = {
      cancelled: false,
      answers: [
        {
          question: "autoCompact 状态读取是否改用 Pi 1.7.0 的 pi.getSettings()？",
          options: ["(Recommended) 改用 pi.getSettings()", "保留 fs.watch"],
          multiSelect: false,
          status: "answered",
          selected: ["(Recommended) 改用 pi.getSettings()"],
        },
        {
          question: "需要补充哪些检查？",
          options: ["Typecheck", "Vitest"],
          multiSelect: true,
          status: "answered",
          selected: ["Typecheck"],
          customText: "Manual TUI smoke",
        },
        {
          question: "可选备注？",
          options: ["A", "B"],
          multiSelect: false,
          status: "skipped",
          selected: [],
        },
      ],
    };

    const result = { content: [{ type: "text" as const, text: formatAnswersForModel(details) }], details };
    const ctx = { isPartial: false };

    const collapsed = renderQuestionResult(result, { expanded: false, isPartial: false }, theme, ctx).render(44);
    for (const line of collapsed) {
      expect(visibleWidth(line)).toBeLessThanOrEqual(44);
    }
    const collapsedPlain = stripAnsi(collapsed.join("\n"));
    expect(collapsedPlain).toContain("? autoCompact");
    expect(collapsedPlain).toContain("> (Recommended) 改用 pi.getSettings()");
    expect(collapsedPlain).toContain("> Typecheck · Manual TUI smoke");
    expect(collapsedPlain).toContain("> (skipped)");
    expect(collapsedPlain).not.toContain("2. 保留 fs.watch");

    const expanded = renderQuestionResult(result, { expanded: true, isPartial: false }, theme, ctx).render(80);
    expect(stripAnsi(expanded.join("\n"))).toContain("2. 保留 fs.watch");
  });

  test("formatAnswersForModel formats multi-select answers as bullet lists without breaking semicolons and preserves single-select format", () => {
    const details: AskQuestionDetails = {
      cancelled: false,
      answers: [
        {
          question: "Which compiler flags?",
          options: ["strict; noImplicitAny", "isolatedModules; verbatimModuleSyntax", "skipLibCheck"],
          multiSelect: true,
          status: "answered",
          selected: ["strict; noImplicitAny", "isolatedModules; verbatimModuleSyntax"],
        },
        {
          question: "Which checks should run in CI?",
          options: ["Typecheck", "Lint"],
          multiSelect: true,
          status: "answered",
          selected: ["Typecheck", "Lint"],
          customText: "Run smoke; verify build",
        },
        {
          question: "Any custom targets?",
          options: ["macOS", "Linux"],
          multiSelect: true,
          status: "answered",
          selected: [],
          customText: "FreeBSD",
        },
        {
          question: "Optional plugins?",
          options: ["A", "B"],
          multiSelect: true,
          status: "skipped",
          selected: [],
        },
        {
          question: "Primary database?",
          options: ["SQLite", "PostgreSQL"],
          multiSelect: false,
          status: "answered",
          selected: ["SQLite"],
        },
        {
          question: "Custom branch name?",
          options: ["main", "dev"],
          multiSelect: false,
          status: "answered",
          selected: [],
          customText: "feat/ask-multi",
        },
      ],
    };

    expect(formatAnswersForModel(details)).toBe(
      [
        "Q1: Which compiler flags?\nAnswers (multi-select, 2 chosen):\n- strict; noImplicitAny\n- isolatedModules; verbatimModuleSyntax",
        "Q2: Which checks should run in CI?\nAnswers (multi-select, 3 chosen):\n- Typecheck\n- Lint\nWrite-in: Run smoke; verify build",
        "Q3: Any custom targets?\nAnswers (multi-select, 1 chosen):\nWrite-in: FreeBSD",
        "Q4: Optional plugins?\nAnswer: (skipped)",
        "Q5: Primary database?\nAnswer: SQLite",
        "Q6: Custom branch name?\nAnswer (write-in): feat/ask-multi",
      ].join("\n\n"),
    );
  });

  test("execute fails safely outside TUI mode and formats model output in TUI mode", async () => {
    const nonTuiCustom = vi.fn();
    const nonTuiCtx = { mode: "rpc", ui: { custom: nonTuiCustom } } as unknown as ExtensionToolContext;
    const nonTuiResult = await askQuestion.execute(
      "call-1",
      { questions: [{ question: "Mode?", options: ["A", "B"] }] },
      undefined,
      undefined,
      nonTuiCtx,
    );
    expect(nonTuiCustom).not.toHaveBeenCalled();
    expect(nonTuiResult.isError).toBe(true);
    expect(nonTuiResult.details.cancelled).toBe(false);
    expect(nonTuiResult.details.error).toContain("interactive TUI mode");
    expect(nonTuiResult.content[0]).toEqual({
      type: "text",
      text: expect.stringContaining("interactive TUI mode"),
    });
    const renderedError = renderQuestionResult(
      nonTuiResult,
      { expanded: false, isPartial: false },
      createMockTheme(),
      { isPartial: false },
    ).render(60);
    expect(stripAnsi(renderedError.join("\n"))).toContain("✗ ask_question requires interactive TUI mode.");
    expect(stripAnsi(renderedError.join("\n"))).not.toContain("Cancelled");

    // Whitespace-only options fail normalization with details.error rather than cancelled.
    const invalidResult = await askQuestion.execute(
      "call-invalid",
      { questions: [{ question: "Bad?", options: ["  ", "  "] }] },
      undefined,
      undefined,
      { mode: "tui", ui: { custom: nonTuiCustom } } as unknown as ExtensionToolContext,
    );
    expect(invalidResult.isError).toBe(true);
    expect(invalidResult.details.cancelled).toBe(false);
    expect(invalidResult.details.error).toContain("at least two non-empty options");

    const tuiCtx = {
      mode: "tui",
      ui: {
        custom: vi.fn(async () => ({
          cancelled: false,
          answers: [
            {
              question: "Mode?",
              options: ["(Recommended) Inline", "Overlay"],
              multiSelect: false,
              status: "answered" as const,
              selected: ["(Recommended) Inline"],
            },
          ],
        })),
      },
    } as unknown as ExtensionToolContext;

    const okResult = await askQuestion.execute(
      "call-2",
      { questions: [{ question: "Mode?", options: ["(Recommended) Inline", "Overlay"] }] },
      undefined,
      undefined,
      tuiCtx,
    );
    expect(okResult.isError).not.toBe(true);
    expect(okResult.details.cancelled).toBe(false);
    expect(okResult.content[0]).toEqual({
      type: "text",
      text: "Q1: Mode?\nAnswer: (Recommended) Inline",
    });
  });
});
