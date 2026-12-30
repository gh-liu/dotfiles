import { join } from "node:path";
import { Type } from "typebox";
import {
  createCodemodeExtension,
  createMcpExtension,
  defineTool,
  getAgentDir,
  type ExtensionToolContext,
} from "@earendil-works/pi-coding-agent";
import { failureResult, runChildSession } from "../../application/delegation-service.ts";
import { bounded, MAX_ERROR_BODY_BYTES } from "../../domain/bounds.ts";
import { ADVISORY_READ_ONLY_TOOLS, EXCLUDED_TOOLS } from "../../domain/role-policy.ts";
import type { ChildAgentSpec, Result } from "../../domain/types.ts";
import { resolveRoleConfig, type RoleSettings } from "../../infrastructure/role-settings.ts";
import { summarizeTask } from "../ui/format.ts";
import { createRenderCall, renderResult } from "../ui/renderer.ts";
import { ORACLE_INSTRUCTIONS, ORACLE_TOOL_DESCRIPTION } from "./oracle-prompts.ts";

const ORACLE_TOOLS = ADVISORY_READ_ONLY_TOOLS;

export type OracleSettings = RoleSettings;

export function resolveOracleConfig(cwd: string, agentDir: string, projectTrusted: boolean): OracleSettings {
  return resolveRoleConfig("oracle", cwd, agentDir, projectTrusted);
}

function buildOracleSpec(promptText: string, agentDir: string, uiBadge?: string): ChildAgentSpec {
  return {
    role: "oracle",
    label: "Oracle",
    writeBoundary: "advisory-readonly",
    ...(uiBadge ? { uiBadge } : {}),
    tools: ORACLE_TOOLS,
    excludeTools: EXCLUDED_TOOLS,
    systemPrompt: ORACLE_INSTRUCTIONS,
    extensionFactories: [createCodemodeExtension(), createMcpExtension({ startupWaitMs: 0 })],
    bindExtensions: true,
    sessionDir: join(agentDir, "sessions", "oracle"),
    sessionNamePrefix: "Oracle",
    promptText,
    resumable: false,
  };
}

function blindBadge(includeParentSession: unknown): string | undefined {
  return includeParentSession === undefined || includeParentSession === false ? "Blind" : undefined;
}

export async function runOracle(
  params: { task: string; includeParentSession?: boolean },
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: Pick<
    ExtensionToolContext,
    "cwd" | "model" | "thinkingLevel" | "isProjectTrusted" | "sessionManager"
  >,
): Promise<Result> {
  const startedAt = Date.now();
  const uiBadge = blindBadge(params.includeParentSession);
  if (signal?.aborted) {
    return failureResult("cancelled", "Oracle cancelled.", ctx, {
      startedAt,
      writeBoundary: "advisory-readonly",
      uiBadge,
    });
  }

  let task: string;
  let includeParentSession = false;
  let agentDir: string;
  let config: OracleSettings;
  try {
    task = typeof params.task === "string" ? params.task.trim() : "";
    if (!task) throw new Error("Missing oracle task.");
    if (params.includeParentSession !== undefined) {
      if (typeof params.includeParentSession !== "boolean") {
        throw new Error("Invalid oracle includeParentSession: expected a boolean.");
      }
      includeParentSession = params.includeParentSession;
    }
    agentDir = getAgentDir();
    config = resolveOracleConfig(ctx.cwd, agentDir, ctx.isProjectTrusted());
  } catch (error) {
    const message = bounded(error instanceof Error ? error.message : String(error), MAX_ERROR_BODY_BYTES);
    return failureResult("error", `Oracle failed: ${message}`, ctx, {
      startedAt,
      writeBoundary: "advisory-readonly",
      uiBadge,
    });
  }

  const parentSessionFile = includeParentSession ? ctx.sessionManager?.getSessionFile() : undefined;
  const promptText = !includeParentSession
    ? `${task}\n\nBlind review mode: parent conversation history is intentionally withheld. Judge solely from this task brief and workspace/referenced artifacts; do not search for or read parent session transcripts.`
    : parentSessionFile
      ? `${task}\n\nParent session file: ${parentSessionFile}\nYou can use the \`read\` tool (with offset/limit) on this JSONL file if you need more context from the conversation that invoked you.`
      : `${task}\n\nContext-aware mode was requested, but the parent session has no readable session file. Judge from this task and workspace artifacts only; do not search for or read other parent session transcripts.`;

  return runChildSession(
    buildOracleSpec(promptText, agentDir, uiBadge),
    {
      description: summarizeTask(task),
      task,
      model: config.model,
      thinking: config.thinkingLevel,
    },
    signal,
    onUpdate,
    ctx,
  );
}

export const oracle = defineTool({
  name: "oracle",
  label: "Oracle",
  description: ORACLE_TOOL_DESCRIPTION,
  promptSnippet: "Get a neutral, evidence-based read-only expert review of high-impact or technically difficult work.",
  promptGuidelines: [
    "Use oracle for neutral, evidence-based review of high-impact designs, plans, or complex changes, and for tough technical trade-offs, invariant risks, or cross-file failures instead of self-reviewing inline or escalating technical judgment. Keep default blind mode (includeParentSession: false) for first-pass independent reviews; pass includeParentSession: true for follow-up reviews, deep debugging, invariant tracing, or narrowing trade-offs where earlier discussion matters.",
  ],
  exposure: "model-only",
  executionMode: "parallel",
  parameters: Type.Object({
    task: Type.String({
      minLength: 1,
      description:
        "The focused review, planning, alternative-analysis, or debugging task. Include the intended outcome, settled constraints, relevant file paths, and scope. Omit authorial justifications in blind mode; summarize prior findings/decisions in context-aware mode.",
    }),
    includeParentSession: Type.Optional(
      Type.Boolean({
        description:
          "Controls review perspective. false (default, blind): withhold parent history for independent first-pass review of designs, plans, or diffs. true (context-aware): expose the parent session JSONL path for follow-up reviews, complex debugging, invariant tracing, or narrowing settled trade-offs where prior conversation context matters.",
      }),
    ),
  }),
  execute: (_id, params, signal, onUpdate, ctx) => runOracle(params, signal, onUpdate, ctx),
  renderCall: createRenderCall("oracle"),
  renderResult,
});
