import { existsSync, realpathSync, statSync } from "node:fs";
import { isAbsolute, join, relative, resolve } from "node:path";
import {
  createAgentSession,
  DefaultResourceLoader,
  getAgentDir,
  ModelRuntime,
  ProjectTrustStore,
  SessionManager,
  SettingsManager,
  type AgentSession,
  type ExtensionFactory,
} from "@earendil-works/pi-coding-agent";
import type { ChildAgentSpec, RunRequest, RunnerContext, Thinking } from "../types.ts";
import { annotateToolDurations } from "../../timing/timing.ts";
import { acquireWritableWorktreeLock } from "./worktree-lock.ts";

const timingExtension: ExtensionFactory = (pi) => {
  pi.on("context", (event) => {
    const messages = annotateToolDurations(event.messages);
    return messages ? { messages } : undefined;
  });
};

export function parseModelId(modelName: string): { provider: string; modelId: string } | undefined {
  const separator = modelName.indexOf("/");
  if (separator <= 0 || separator === modelName.length - 1) return undefined;
  return {
    provider: modelName.slice(0, separator),
    modelId: modelName.slice(separator + 1),
  };
}

export function canonicalPath(dir: string): string {
  try {
    return realpathSync(dir);
  } catch {
    return resolve(dir);
  }
}

export function comparePaths(base: string, target: string): { same: boolean; within: boolean } {
  const rel = relative(canonicalPath(base), canonicalPath(target));
  if (!rel) return { same: true, within: false };
  return { same: false, within: !isAbsolute(rel) && !/^\.\.(?:[\\/]|$)/.test(rel) };
}

export function resolveTargetCwd(parentCwd: string, requested?: string, label = "Subagent"): string {
  if (requested === undefined) return parentCwd;
  const raw = requested.trim();
  if (!raw) throw new Error(`${label} cwd must not be empty.`);
  const target = resolve(parentCwd, raw);
  let stats;
  try {
    stats = statSync(target);
  } catch {
    throw new Error(`${label} cwd does not exist: ${target}`);
  }
  if (!stats.isDirectory()) throw new Error(`${label} cwd is not a directory: ${target}`);
  return target;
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
function createChildSettings(targetCwd: string, agentDir: string, projectTrusted: boolean): SettingsManager {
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

export interface PreparedChildSession {
  description: string;
  targetCwd: string;
  sameCwd: boolean;
  effectiveModel: string;
  requestedThinking: Thinking;
  effectiveThinking: Thinking;
  session: AgentSession;
  sessionManager: SessionManager;
  releaseWorktreeLock?: () => void;
}

export async function prepareChildSession(
  spec: ChildAgentSpec,
  request: RunRequest,
  ctx: RunnerContext,
  signal: AbortSignal | undefined,
  checkCancelled: () => void,
): Promise<PreparedChildSession> {
  const description = request.description.trim();
  if (!description) throw new Error(`${spec.label} description must not be empty.`);
  if (!request.task.trim()) throw new Error(`${spec.label} task must not be empty.`);

  const targetCwd = resolveTargetCwd(ctx.cwd, request.cwd, spec.label);
  const sameCwd = comparePaths(ctx.cwd, targetCwd).same;

  const parentModel = ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined;
  const modelName = request.model ?? parentModel;
  if (!modelName) throw new Error("No parent model selected; refusing a fallback model.");
  const parsedModel = parseModelId(modelName);
  if (!parsedModel) throw new Error("Model must use provider/model-id format.");

  const requestedThinking = request.thinking ?? ctx.thinkingLevel;
  if (!requestedThinking) {
    throw new Error("No parent or requested thinking level; refusing an implicit default.");
  }

  const releaseWorktreeLock =
    spec.writeBoundary === "writable" ? acquireWritableWorktreeLock(targetCwd, description) : undefined;

  try {
    const agentDir = getAgentDir();
    const projectTrusted = resolveProjectTrust(ctx.cwd, targetCwd, agentDir, ctx.isProjectTrusted());
    const settings = createChildSettings(targetCwd, agentDir, projectTrusted);

    const loader = new DefaultResourceLoader({
      cwd: targetCwd,
      agentDir,
      settingsManager: settings,
      noExtensions: true,
      noPromptTemplates: true,
      noThemes: true,
      extensionFactories: [...spec.extensionFactories, timingExtension],
      appendSystemPromptOverride: (base) => [...base, spec.systemPrompt],
    });
    await loader.reload();
    checkCancelled();

    const runtime = await ModelRuntime.create({
      authPath: join(agentDir, "auth.json"),
      modelsPath: join(agentDir, "models.json"),
      signal,
    });
    checkCancelled();

    const model = runtime.getModel(parsedModel.provider, parsedModel.modelId);
    if (!model) {
      throw new Error(
        `Child cannot resolve ${modelName} from configured providers. Dynamic parent providers/routers are not inherited.`,
      );
    }

    const sessionManager = SessionManager.create(targetCwd, spec.sessionDir);
    const { session } = await createAgentSession({
      cwd: targetCwd,
      agentDir,
      modelRuntime: runtime,
      model,
      thinkingLevel: requestedThinking,
      settingsManager: settings,
      resourceLoader: loader,
      sessionManager,
      tools: spec.tools,
      excludeTools: spec.excludeTools,
    });

    return {
      description,
      targetCwd,
      sameCwd,
      effectiveModel: `${model.provider}/${model.id}`,
      requestedThinking,
      effectiveThinking: session.thinkingLevel,
      session,
      sessionManager,
      releaseWorktreeLock,
    };
  } catch (error) {
    releaseWorktreeLock?.();
    throw error;
  }
}
