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
import { EXCLUDED_TOOLS, READ_ONLY_TOOLS } from "./subagent.ts";

const THINKING_LEVEL_SET = new Set<Thinking>(THINKING_LEVELS);
const ALLOWED_SETTINGS_KEYS = new Set(["model", "thinkingLevel"]);

export const ADVISORY_READONLY_TOOLS = [...READ_ONLY_TOOLS, "bash"];

export interface AdvisoryToolSettings {
  model?: string;
  thinkingLevel?: Thinking;
}

export interface AdvisoryToolDefinitionOptions {
  name: string;
  label: string;
  settingsKey: string;
  sessionSubdir: string;
  systemPrompt: string;
  description: string;
  promptSnippet: string;
  taskDescription: string;
  allowParentSessionControl?: boolean;
}

export interface AdvisoryToolParams {
  task: string;
  includeParentSession?: boolean;
}

function parseAdvisorySection(raw: unknown, sectionKey: string, source: string): AdvisoryToolSettings {
  if (raw === undefined) return {};
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw new Error(`Invalid ${sectionKey} setting in ${source} settings.json: expected an object.`);
  }
  const obj = raw as Record<string, unknown>;
  const unknownKeys = Object.keys(obj).filter((key) => !ALLOWED_SETTINGS_KEYS.has(key));
  if (unknownKeys.length > 0) {
    throw new Error(
      `Unknown ${sectionKey} setting key(s) in ${source} settings.json: ${unknownKeys.join(", ")}. Allowed keys: model, thinkingLevel.`,
    );
  }
  const parsed: AdvisoryToolSettings = {};
  if (obj.model !== undefined) {
    if (typeof obj.model !== "string" || !parseModelId(obj.model.trim())) {
      throw new Error(
        `Invalid ${sectionKey}.model in ${source} settings.json: expected a non-empty "provider/model-id" string.`,
      );
    }
    parsed.model = obj.model.trim();
  }
  if (obj.thinkingLevel !== undefined) {
    if (typeof obj.thinkingLevel !== "string" || !THINKING_LEVEL_SET.has(obj.thinkingLevel as Thinking)) {
      throw new Error(
        `Invalid ${sectionKey}.thinkingLevel in ${source} settings.json: expected one of ${THINKING_LEVELS.join(", ")}.`,
      );
    }
    parsed.thinkingLevel = obj.thinkingLevel as Thinking;
  }
  return parsed;
}

export function resolveAdvisoryConfig(
  sectionKey: string,
  cwd: string,
  agentDir: string,
  projectTrusted: boolean,
): AdvisoryToolSettings {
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
  const globalRaw = (settings.getGlobalSettings() as Record<string, unknown>)[sectionKey];
  const projectRaw = projectTrusted
    ? (settings.getProjectSettings() as Record<string, unknown>)[sectionKey]
    : undefined;
  return {
    ...parseAdvisorySection(globalRaw, sectionKey, "global"),
    ...parseAdvisorySection(projectRaw, sectionKey, "project"),
  };
}

function buildAdvisorySpec(
  options: Pick<AdvisoryToolDefinitionOptions, "label" | "sessionSubdir" | "systemPrompt">,
  promptText: string,
  agentDir: string,
  uiBadge?: string,
): ChildAgentSpec {
  return {
    label: options.label,
    writeBoundary: "advisory-readonly",
    ...(uiBadge ? { uiBadge } : {}),
    tools: ADVISORY_READONLY_TOOLS,
    excludeTools: EXCLUDED_TOOLS,
    systemPrompt: options.systemPrompt,
    extensionFactories: [createCodemodeExtension(), createMcpExtension({ startupWaitMs: 0 })],
    bindExtensions: true,
    sessionDir: join(agentDir, "sessions", options.sessionSubdir),
    sessionNamePrefix: options.label,
    promptText,
  };
}

export async function runAdvisoryTool(
  options: Pick<
    AdvisoryToolDefinitionOptions,
    "name" | "label" | "settingsKey" | "sessionSubdir" | "systemPrompt" | "allowParentSessionControl"
  >,
  params: AdvisoryToolParams,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: Pick<ExtensionToolContext, "cwd" | "model" | "thinkingLevel" | "isProjectTrusted" | "sessionManager">,
): Promise<Result> {
  const startedAt = Date.now();
  if (signal?.aborted) {
    return failureResult("cancelled", `${options.label} cancelled.`, ctx, {
      startedAt,
      writeBoundary: "advisory-readonly",
    });
  }

  let task: string;
  let includeParentSession = true;
  let agentDir: string;
  let config: AdvisoryToolSettings;
  try {
    task = typeof params.task === "string" ? params.task.trim() : "";
    if (!task) throw new Error(`Missing ${options.name} task.`);
    if (options.allowParentSessionControl && params.includeParentSession !== undefined) {
      if (typeof params.includeParentSession !== "boolean") {
        throw new Error(`Invalid ${options.name} includeParentSession: expected a boolean.`);
      }
      includeParentSession = params.includeParentSession;
    }
    agentDir = getAgentDir();
    config = resolveAdvisoryConfig(options.settingsKey, ctx.cwd, agentDir, ctx.isProjectTrusted());
  } catch (error) {
    const message = bounded(error instanceof Error ? error.message : String(error), MAX_ERROR_BODY_BYTES);
    return failureResult("error", `${options.label} failed: ${message}`, ctx, {
      startedAt,
      writeBoundary: "advisory-readonly",
    });
  }

  const parentSessionFile = includeParentSession ? ctx.sessionManager?.getSessionFile() : undefined;
  const promptText = !includeParentSession
    ? `${task}\n\nBlind review mode: parent conversation history is intentionally withheld. Judge solely from this task brief and workspace/referenced artifacts; do not search for or read parent session transcripts.`
    : parentSessionFile
      ? `${task}\n\nParent session file: ${parentSessionFile}\nYou can use the \`read\` tool (with offset/limit) on this JSONL file if you need more context from the conversation that invoked you.`
      : task;

  return runChildSession(
    buildAdvisorySpec(options, promptText, agentDir, includeParentSession ? undefined : "Blind"),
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

export function createAdvisoryTool(options: AdvisoryToolDefinitionOptions) {
  const parameters = options.allowParentSessionControl
    ? Type.Object({
        task: Type.String({
          minLength: 1,
          description: options.taskDescription,
        }),
        includeParentSession: Type.Optional(
          Type.Boolean({
            description:
              "Whether to pass the parent session JSONL path for prior-context lookup (default true). Set false for blind review isolated from parent conversation history.",
          }),
        ),
      })
    : Type.Object({
        task: Type.String({
          minLength: 1,
          description: options.taskDescription,
        }),
      });

  return defineTool({
    name: options.name,
    label: options.label,
    description: options.description,
    promptSnippet: options.promptSnippet,
    exposure: "model-only",
    executionMode: "parallel",
    parameters,
    execute: (_id, params, signal, onUpdate, ctx) => runAdvisoryTool(options, params, signal, onUpdate, ctx),
    renderCall: createRenderCall(options.name),
    renderResult,
  });
}
