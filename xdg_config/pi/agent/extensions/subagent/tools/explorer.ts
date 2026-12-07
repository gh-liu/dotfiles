import type { ExtensionToolContext } from "@earendil-works/pi-coding-agent";
import type { Result } from "../types.ts";
import {
  createAdvisoryTool,
  resolveAdvisoryConfig,
  runAdvisoryTool,
  type AdvisoryToolDefinitionOptions,
  type AdvisoryToolSettings,
} from "./advisory-readonly.ts";
import { EXPLORER_INSTRUCTIONS, EXPLORER_TOOL_DESCRIPTION } from "./explorer-prompts.ts";

export type ExplorerSettings = AdvisoryToolSettings;

const EXPLORER_OPTIONS: AdvisoryToolDefinitionOptions = {
  name: "explorer",
  label: "Explorer",
  settingsKey: "explorer",
  sessionSubdir: "explorer",
  systemPrompt: EXPLORER_INSTRUCTIONS,
  description: EXPLORER_TOOL_DESCRIPTION,
  promptSnippet: "Fast explorer for rapid codebase discovery, tracing, and fact-finding (read-only by instruction).",
  taskDescription:
    "The focused exploration question: what to locate, trace, or verify, known starting paths/symbols, scope limits, and desired output shape.",
};

export function resolveExplorerConfig(
  cwd: string,
  agentDir: string,
  projectTrusted: boolean,
): ExplorerSettings {
  return resolveAdvisoryConfig("explorer", cwd, agentDir, projectTrusted);
}

export function runExplorer(
  params: { task: string },
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: Pick<ExtensionToolContext, "cwd" | "model" | "thinkingLevel" | "isProjectTrusted" | "sessionManager">,
): Promise<Result> {
  return runAdvisoryTool(EXPLORER_OPTIONS, params, signal, onUpdate, ctx);
}

export const explorer = createAdvisoryTool(EXPLORER_OPTIONS);
