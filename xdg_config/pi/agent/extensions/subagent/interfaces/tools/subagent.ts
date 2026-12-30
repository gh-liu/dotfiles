import { fileURLToPath } from "node:url";
import { Type } from "typebox";
import { StringEnum } from "@earendil-works/pi-ai";
import { defineTool } from "@earendil-works/pi-coding-agent";
import { runSubagentDelegation } from "../../application/delegation-service.ts";
import {
  ADVISORY_READ_ONLY_TOOLS,
  buildSubagentSpec,
  EXCLUDED_TOOLS,
  handoffPrompt,
  READ_ONLY_TOOLS,
  WRITE_TOOLS,
} from "../../domain/role-policy.ts";
import {
  THINKING_LEVELS,
  type Result,
  type RunnerContext,
  type SubagentParams,
  type Thinking,
} from "../../domain/types.ts";
import { renderCall, renderResult } from "../ui/renderer.ts";

export {
  ADVISORY_READ_ONLY_TOOLS,
  buildSubagentSpec,
  EXCLUDED_TOOLS,
  handoffPrompt,
  READ_ONLY_TOOLS,
  WRITE_TOOLS,
};

const readmePath = fileURLToPath(new URL("../../README.md", import.meta.url));

export function runSubagent(
  params: SubagentParams,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: RunnerContext,
): Promise<Result> {
  return runSubagentDelegation(params, signal, onUpdate, ctx);
}

export const delegationParameters = Type.Object({
  description: Type.String({ minLength: 1, maxLength: 160, description: "Short task title for the UI." }),
  task: Type.String({
    minLength: 1,
    description:
      "Self-contained brief (or follow-up instruction when resuming): goal, references (file paths/lines over pasted blocks), scope/non-goals, write boundaries, user constraints/approvals, acceptance checks and deliverable format.",
  }),
  resume: Type.Optional(
    Type.String({
      minLength: 1,
      description:
        "Existing subagent session ID to resume from prior history. Preserves original readOnly and cwd boundaries; defaults to the session's previous model and thinking unless overridden.",
    }),
  ),
  model: Type.Optional(
    Type.String({
      minLength: 3,
      description: "Override with a configured provider/model-id; unknown models fail without fallback.",
    }),
  ),
  thinking: Type.Optional(
    Type.Unsafe<Thinking>(
      StringEnum(THINKING_LEVELS, {
        description:
          "Override for a clear task-specific benefit; user instructions win. Unsupported levels may be clamped.",
      }),
    ),
  ),
  readOnly: Type.Optional(
    Type.Boolean({
      description: "Restrict child to read, grep, find, ls, and codemode (no write, edit, or bash). Defaults to false for new sessions; must match the original session when resuming.",
    }),
  ),
  cwd: Type.Optional(
    Type.String({
      minLength: 1,
      description:
        "Working directory for the child (absolute or relative to parent cwd), e.g. a git worktree. Defaults to parent cwd for new sessions; must match the original session when resuming.",
    }),
  ),
});

export const subagent = defineTool({
  name: "subagent",
  label: "Subagent",
  description: `Delegate one bounded task to a Pi child session with isolated context, not an OS sandbox. Supports resuming an existing subagent session via resume (pass the returned session ID to continue after a blocker, follow-up, error, or cancellation). Parent permission hooks are not inherited; delegate only authorized work. Reference: ${readmePath}.`,
  promptSnippet: "Delegate bounded work to an isolated Pi child session (new or resumed) with explicit read-only or writable boundaries.",
  promptGuidelines: [
    "Use subagent for independent tasks, long or noisy build/test/debug loops, fresh-context implementation, or strict read-only analysis when the result is more useful than inline work.",
    "Prefer resuming an existing subagent via `resume` (passing its returned session ID) after a blocker, follow-up edit, error, or cancellation instead of starting from scratch.",
    "Use subagent for execution or runtime diagnosis loops; prefer scout for factual exploration and oracle for neutral review of high-impact work or unresolved technical trade-offs.",
  ],
  exposure: "model-only",
  executionMode: "parallel",
  parameters: delegationParameters,
  execute: (_id, params, signal, onUpdate, ctx) => runSubagent(params, signal, onUpdate, ctx),
  renderCall,
  renderResult,
});
