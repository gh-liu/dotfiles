import { SettingsManager } from "@earendil-works/pi-coding-agent";
import { THINKING_LEVELS, type Thinking } from "../domain/types.ts";
import { parseModelId } from "./pi-runtime.ts";

type Role = "subagent" | "oracle" | "scout";

type RoleSection = "subagent" | "oracle" | "scout";

const THINKING_LEVEL_SET = new Set<Thinking>(THINKING_LEVELS);
const ALLOWED_KEYS = new Set(["model", "thinkingLevel", "icon"]);
const SUBAGENT_KEYS = new Set(["model", "thinkingLevel", "icon", "badges", "widget", "subagent", "oracle", "scout"]);

export interface RoleSettings {
  model?: string;
  thinkingLevel?: Thinking;
  /** Display-only role marker. */
  icon?: string;
}

function parseSection(role: RoleSection, raw: unknown, source: string): RoleSettings {
  if (raw === undefined) return {};
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw new Error(`Invalid ${role} setting in ${source} settings.json: expected an object.`);
  }
  const obj = raw as Record<string, unknown>;
  const unknownKeys = Object.keys(obj).filter((key) => !(role === "subagent" ? SUBAGENT_KEYS : ALLOWED_KEYS).has(key));
  if (unknownKeys.length > 0) {
    throw new Error(
      `Unknown ${role} setting key(s) in ${source} settings.json: ${unknownKeys.join(", ")}. Allowed keys: model, thinkingLevel, icon.`,
    );
  }
  const parsed: RoleSettings = {};
  if (obj.model !== undefined) {
    if (typeof obj.model !== "string" || !parseModelId(obj.model.trim())) {
      throw new Error(
        `Invalid ${role}.model in ${source} settings.json: expected a non-empty "provider/model-id" string.`,
      );
    }
    parsed.model = obj.model.trim();
  }
  if (obj.thinkingLevel !== undefined) {
    if (typeof obj.thinkingLevel !== "string" || !THINKING_LEVEL_SET.has(obj.thinkingLevel as Thinking)) {
      throw new Error(
        `Invalid ${role}.thinkingLevel in ${source} settings.json: expected one of ${THINKING_LEVELS.join(", ")}.`,
      );
    }
    parsed.thinkingLevel = obj.thinkingLevel as Thinking;
  }
  if (obj.icon !== undefined) {
    if (typeof obj.icon !== "string" || !obj.icon.trim() || /[\x00-\x1f\x7f-\x9f]/.test(obj.icon)) {
      throw new Error(
        `Invalid ${role}.icon in ${source} settings.json: expected a non-empty icon without control characters.`,
      );
    }
    parsed.icon = obj.icon.trim();
  }
  return parsed;
}

export function resolveRoleConfig(
  role: Role,
  cwd: string,
  agentDir: string,
  projectTrusted: boolean,
): RoleSettings {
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
  const globalSettings = settings.getGlobalSettings() as Record<string, unknown>;
  const projectSettings = projectTrusted ? (settings.getProjectSettings() as Record<string, unknown>) : undefined;

  // All subagent roles are configured under the shared subagent section.
  const globalSubagent = globalSettings.subagent;
  const projectSubagent = projectSettings?.subagent;
  const globalParent = parseSection("subagent", globalSubagent, "global");
  const projectParent = parseSection("subagent", projectSubagent, "project");
  if (role === "subagent") return { ...globalParent, ...projectParent };

  const globalRole =
    typeof globalSubagent === "object" && globalSubagent !== null && !Array.isArray(globalSubagent)
      ? (globalSubagent as Record<string, unknown>)[role]
      : undefined;
  const projectRole =
    typeof projectSubagent === "object" && projectSubagent !== null && !Array.isArray(projectSubagent)
      ? (projectSubagent as Record<string, unknown>)[role]
      : undefined;
  return {
    ...parseSection(role, globalRole, "global"),
    ...parseSection(role, projectRole, "project"),
  };
}
