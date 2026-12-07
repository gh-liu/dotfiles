import type { ExtensionToolContext } from "@earendil-works/pi-coding-agent";
import type { Result } from "../types.ts";
import {
  createAdvisoryTool,
  resolveAdvisoryConfig,
  runAdvisoryTool,
  type AdvisoryToolDefinitionOptions,
  type AdvisoryToolSettings,
} from "./advisory-readonly.ts";
import { ORACLE_INSTRUCTIONS, ORACLE_TOOL_DESCRIPTION } from "./oracle-prompts.ts";

export type OracleSettings = AdvisoryToolSettings;

const ORACLE_OPTIONS: AdvisoryToolDefinitionOptions = {
  name: "oracle",
  label: "Oracle",
  settingsKey: "oracle",
  sessionSubdir: "oracle",
  systemPrompt: ORACLE_INSTRUCTIONS,
  description: ORACLE_TOOL_DESCRIPTION,
  promptSnippet:
    "Consult an expert advisor for requested reviews and unresolved high-impact decisions (read-only by instruction).",
  taskDescription:
    "The focused review, planning, alternative-analysis, or debugging task. Include the intended outcome and settled constraints, name relevant files by path, and constrain the scope.",
  allowParentSessionControl: true,
};

export function resolveOracleConfig(
  cwd: string,
  agentDir: string,
  projectTrusted: boolean,
): OracleSettings {
  return resolveAdvisoryConfig("oracle", cwd, agentDir, projectTrusted);
}

export function runOracle(
  params: { task: string; includeParentSession?: boolean },
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: Pick<
    ExtensionToolContext,
    "cwd" | "model" | "thinkingLevel" | "isProjectTrusted" | "sessionManager"
  >,
): Promise<Result> {
  return runAdvisoryTool(ORACLE_OPTIONS, params, signal, onUpdate, ctx);
}

export const oracle = createAdvisoryTool(ORACLE_OPTIONS);
