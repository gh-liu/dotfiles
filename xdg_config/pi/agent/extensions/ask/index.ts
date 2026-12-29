import { fileURLToPath } from "node:url";
import { Type } from "typebox";
import { defineTool, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { runQuestionPrompt } from "./prompt.ts";
import { renderQuestionCall, renderQuestionResult } from "./render.ts";
import { normalizeQuestions } from "./state.ts";
import type { AskQuestionDetails, AskQuestionParams } from "./types.ts";

const readmePath = fileURLToPath(new URL("./README.md", import.meta.url));

const QuestionItemSchema = Type.Object({
  question: Type.String({
    minLength: 1,
    description: "Question text without numbering or 'select all that apply' hints.",
  }),
  options: Type.Array(Type.String({ minLength: 1 }), {
    minItems: 2,
    description:
      "Unnumbered choices without an 'Other' option; the UI adds numbering and 'Write-in...'. For single-select questions only, optionally put an evidence-backed default first prefixed with '(Recommended) '; keep preference-based, symmetric, and multi-select choices neutral.",
  }),
  multiSelect: Type.Optional(
    Type.Boolean({
      description:
        "Set to true when multiple options can apply at the same time (default false). The user toggles choices with space or number keys and confirms with enter; all selected options are returned, and the UI automatically shows a multi-select hint.",
    }),
  ),
});

const AskQuestionParamsSchema = Type.Object({
  questions: Type.Array(QuestionItemSchema, {
    minItems: 1,
    maxItems: 5,
    description: "1-5 questions to ask the user in sequence.",
  }),
});

export function formatAnswersForModel(details: AskQuestionDetails): string {
  if (details.cancelled) {
    return "User cancelled the question prompt. Do not assume answers; wait for further instruction.";
  }

  return details.answers
    .map((item, idx) => {
      const header = `Q${idx + 1}: ${item.question}`;
      if (item.status === "skipped") {
        return `${header}\nAnswer: (skipped)`;
      }
      if (item.multiSelect) {
        const totalChosen = item.selected.length + (item.customText ? 1 : 0);
        const lines = [header, `Answers (multi-select, ${totalChosen} chosen):`];
        for (const choice of item.selected) {
          lines.push(`- ${choice}`);
        }
        if (item.customText) {
          lines.push(`Write-in: ${item.customText}`);
        }
        return lines.join("\n");
      }
      if (item.selected.length > 0 && item.customText) {
        return `${header}\nAnswer: ${item.selected.join("; ")}\nWrite-in: ${item.customText}`;
      }
      if (item.customText) {
        return `${header}\nAnswer (write-in): ${item.customText}`;
      }
      return `${header}\nAnswer: ${item.selected.join("; ")}`;
    })
    .join("\n\n");
}

export const askQuestion = defineTool({
  name: "ask_question",
  label: "Ask Question",
  exposure: "model-only",
  executionMode: "sequential",
  renderShell: "self",
  promptSnippet: "Ask the user structured questions when requirements or decisions need clarification.",
  promptGuidelines: [
    "Use ask_question when requirements, scope, or trade-offs are ambiguous and a user decision is needed; do not use it for trivial yes/no questions or when the answer is already established. Call it separately from actions that depend on the answer: a skipped or cancelled question grants no approval.",
    "When using ask_question, mark a single-select option as `(Recommended)` only when clear objective engineering evidence or constraints support that default; keep personal preferences, symmetric trade-offs, and multi-select choices neutral. Do not require a recommendation.",
    "In ask_question, set `multiSelect` to true whenever options are not mutually exclusive; do not add 'select all that apply' because the interaction supplies that guidance.",
  ],
  description: `Ask the user 1-5 structured questions in Pi's inline TUI. Use when requirements, scope, or trade-offs need a user decision, rather than asking trivial yes/no questions or sending a long questionnaire. Reference: ${readmePath} (return semantics, cancellation, non-TUI fallback).`,
  parameters: AskQuestionParamsSchema,

  async execute(_toolCallId, params: AskQuestionParams, signal, _onUpdate, ctx) {
    if (ctx.mode !== "tui") {
      const error = "ask_question requires interactive TUI mode.";
      const details: AskQuestionDetails = { cancelled: false, error, answers: [] };
      return {
        isError: true,
        content: [{ type: "text", text: `Error: ${error}` }],
        details,
      };
    }

    let questions;
    try {
      questions = normalizeQuestions(params.questions);
    } catch (err) {
      const error = err instanceof Error ? err.message : String(err);
      const details: AskQuestionDetails = { cancelled: false, error, answers: [] };
      return {
        isError: true,
        content: [{ type: "text", text: `Error: ${error}` }],
        details,
      };
    }

    const details = await runQuestionPrompt(questions, ctx, signal);
    return {
      content: [{ type: "text", text: formatAnswersForModel(details) }],
      details,
    };
  },

  renderCall: renderQuestionCall,
  renderResult: renderQuestionResult,
});

export default function ask(pi: ExtensionAPI) {
  pi.registerTool(askQuestion);
  pi.on("session_start", (_event, ctx) => {
    if (ctx.mode === "tui") return;
    const active = pi.getActiveTools();
    if (active.includes(askQuestion.name)) {
      pi.setActiveTools(active.filter((name) => name !== askQuestion.name));
    }
  });
}
