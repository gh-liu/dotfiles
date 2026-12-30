import { existsSync } from "node:fs";
import { join } from "node:path";
import {
  ProjectTrustStore,
  SettingsManager,
  type ExtensionFactory,
} from "@earendil-works/pi-coding-agent";
import { annotateToolDurations } from "../../timing/timing.ts";
import { comparePaths } from "./path-utils.ts";

export const timingExtension: ExtensionFactory = (pi) => {
  pi.on("context", (event) => {
    const messages = annotateToolDurations(event.messages);
    return messages ? { messages } : undefined;
  });
};

/**
 * Force Pi's prompt projection to collapse historical system messages into the current
 * trust-checked system prompt so revoked project guidance is never replayed on resume.
 */
export const collapseResumedSystemPromptExtension: ExtensionFactory = (pi) => {
  pi.on("before_agent_start", (event) => ({
    systemPrompt: event.systemPrompt,
  }));
};

export function parseModelId(modelName: string): { provider: string; modelId: string } | undefined {
  const separator = modelName.indexOf("/");
  if (separator <= 0 || separator === modelName.length - 1) return undefined;
  return {
    provider: modelName.slice(0, separator),
    modelId: modelName.slice(separator + 1),
  };
}

export function resolveProjectTrust(
  parentCwd: string,
  targetCwd: string,
  agentDir: string,
  parentTrusted: boolean,
): boolean {
  const { same, within } = comparePaths(parentCwd, targetCwd);
  if (same) return parentTrusted;
  const stored = existsSync(join(agentDir, "trust.json"))
    ? new ProjectTrustStore(agentDir).get(targetCwd)
    : null;
  if (stored !== null) return stored;
  return within ? parentTrusted : false;
}

/** Build an in-memory SettingsManager with cache warming disabled without touching disk config. */
export function createChildSettings(
  targetCwd: string,
  agentDir: string,
  projectTrusted: boolean,
): SettingsManager {
  const options = { projectTrusted };
  const source = SettingsManager.create(targetCwd, agentDir, options);
  const stored = {
    global: JSON.stringify({ ...source.getGlobalSettings(), cacheWarming: "off" }),
    project: JSON.stringify(source.getProjectSettings()),
  };
  return SettingsManager.fromStorage(
    {
      withLock(scope, fn) {
        const next = fn(stored[scope]);
        if (next !== undefined) stored[scope] = next;
      },
    },
    options,
  );
}
