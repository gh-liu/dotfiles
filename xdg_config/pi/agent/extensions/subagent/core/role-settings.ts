import { SettingsManager } from "@earendil-works/pi-coding-agent";
import { THINKING_LEVELS, type Thinking } from "../types.ts";
import { parseModelId } from "./environment.ts";

type Role = "worker" | "oracle" | "scout";

const THINKING_LEVEL_SET = new Set<Thinking>(THINKING_LEVELS);
const ALLOWED_KEYS = new Set(["model", "thinkingLevel"]);

export interface RoleSettings {
  model?: string;
  thinkingLevel?: Thinking;
}

function parseSection(role: Role, raw: unknown, source: string): RoleSettings {
  if (raw === undefined) return {};
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw new Error(`Invalid ${role} setting in ${source} settings.json: expected an object.`);
  }
  const obj = raw as Record<string, unknown>;
  const unknownKeys = Object.keys(obj).filter((key) => !ALLOWED_KEYS.has(key));
  if (unknownKeys.length > 0) {
    throw new Error(
      `Unknown ${role} setting key(s) in ${source} settings.json: ${unknownKeys.join(", ")}. Allowed keys: model, thinkingLevel.`,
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
  const globalRaw = (settings.getGlobalSettings() as Record<string, unknown>)[role];
  const projectRaw = projectTrusted
    ? (settings.getProjectSettings() as Record<string, unknown>)[role]
    : undefined;
  return {
    ...parseSection(role, globalRaw, "global"),
    ...parseSection(role, projectRaw, "project"),
  };
}
