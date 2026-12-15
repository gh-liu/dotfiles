import { join } from "node:path";
import { Type } from "typebox";
import {
  createCodemodeExtension,
  createMcpExtension,
  defineTool,
  getAgentDir,
  SettingsManager,
  type ExtensionToolContext,
} from "@earendil-works/pi-coding-agent";
import { bounded, MAX_ERROR_BODY_BYTES } from "../core/bounds.ts";
import { parseModelId } from "../core/environment.ts";
import { failureResult, runChildSession } from "../core/session-runner.ts";
import { THINKING_LEVELS, type ChildAgentSpec, type Result, type Thinking } from "../types.ts";
import { summarizeTask } from "../ui/format.ts";
import { createRenderCall, renderResult } from "../ui/renderer.ts";
import { ORACLE_INSTRUCTIONS, ORACLE_TOOL_DESCRIPTION } from "./oracle-prompts.ts";
import { READ_ONLY_TOOLS } from "./subagent.ts";

const THINKING_LEVEL_SET = new Set<Thinking>(THINKING_LEVELS);
const ALLOWED_ORACLE_KEYS = new Set(["model", "thinkingLevel"]);

const ORACLE_TOOLS = [...READ_ONLY_TOOLS, "bash"];
const ORACLE_EXCLUDED_TOOLS = ["subagent", "oracle"];

export interface OracleSettings {
  model?: string;
  thinkingLevel?: Thinking;
}

function parseOracleSection(raw: unknown, source: string): OracleSettings {
  if (raw === undefined) return {};
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw new Error(`Invalid oracle setting in ${source} settings.json: expected an object.`);
  }
  const obj = raw as Record<string, unknown>;
  const unknownKeys = Object.keys(obj).filter((key) => !ALLOWED_ORACLE_KEYS.has(key));
  if (unknownKeys.length > 0) {
    throw new Error(
      `Unknown oracle setting key(s) in ${source} settings.json: ${unknownKeys.join(", ")}. Allowed keys: model, thinkingLevel.`,
    );
  }
  const parsed: OracleSettings = {};
  if (obj.model !== undefined) {
    if (typeof obj.model !== "string" || !parseModelId(obj.model.trim())) {
      throw new Error(
        `Invalid oracle.model in ${source} settings.json: expected a non-empty "provider/model-id" string.`,
      );
    }
    parsed.model = obj.model.trim();
  }
  if (obj.thinkingLevel !== undefined) {
    if (typeof obj.thinkingLevel !== "string" || !THINKING_LEVEL_SET.has(obj.thinkingLevel as Thinking)) {
      throw new Error(
        `Invalid oracle.thinkingLevel in ${source} settings.json: expected one of ${THINKING_LEVELS.join(", ")}.`,
      );
    }
    parsed.thinkingLevel = obj.thinkingLevel as Thinking;
  }
  return parsed;
}

export function resolveOracleConfig(
  cwd: string,
  agentDir: string,
  projectTrusted: boolean,
): OracleSettings {
  const settings = SettingsManager.create(cwd, agentDir, { projectTrusted });
  const relevantError = settings.drainErrors().find(
    (err) => err.scope === "global" || (projectTrusted && err.scope === "project"),
  );
  if (relevantError) {
    const location = relevantError.path
      ? `${relevantError.scope} settings.json (${relevantError.path})`
      : `${relevantError.scope} settings.json`;
    throw new Error(`Failed to load ${location}: ${relevantError.error.message}`);
  }
  const globalRaw = (settings.getGlobalSettings() as Record<string, unknown>).oracle;
  const projectRaw = projectTrusted
    ? (settings.getProjectSettings() as Record<string, unknown>).oracle
    : undefined;
  return {
    ...parseOracleSection(globalRaw, "global"),
    ...parseOracleSection(projectRaw, "project"),
  };
}

function buildOracleSpec(promptText: string, agentDir: string, uiBadge?: string): ChildAgentSpec {
  return {
    label: "Oracle",
    writeBoundary: "advisory-readonly",
    ...(uiBadge ? { uiBadge } : {}),
    tools: ORACLE_TOOLS,
    excludeTools: ORACLE_EXCLUDED_TOOLS,
    systemPrompt: ORACLE_INSTRUCTIONS,
    extensionFactories: [createCodemodeExtension(), createMcpExtension({ startupWaitMs: 0 })],
    bindExtensions: true,
    sessionDir: join(agentDir, "sessions", "oracle"),
    sessionNamePrefix: "Oracle",
    promptText,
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
      : task;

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
  promptSnippet: "Consult an expert on explicit request, for independent review of high-impact work, or when investigation leaves critical issues unresolved (read-only by instruction).",
  exposure: "model-only",
  executionMode: "parallel",
  parameters: Type.Object({
    task: Type.String({
      minLength: 1,
      description:
        "The focused review, planning, alternative-analysis, or debugging task. Include the intended outcome and settled constraints, name relevant files by path, and constrain the scope.",
    }),
    includeParentSession: Type.Optional(
      Type.Boolean({
        description:
          "Pass true to expose the parent session JSONL path for prior-context lookup. Defaults to false (blind review isolated from parent conversation history).",
      }),
    ),
  }),
  execute: (_id, params, signal, onUpdate, ctx) => runOracle(params, signal, onUpdate, ctx),
  renderCall: createRenderCall("oracle"),
  renderResult,
});
