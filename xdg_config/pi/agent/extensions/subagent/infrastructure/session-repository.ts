import { closeSync, existsSync, openSync, readdirSync, readFileSync, readSync, realpathSync, statSync } from "node:fs";
import { isAbsolute, join } from "node:path";
import {
  createAgentSession,
  DefaultResourceLoader,
  getAgentDir,
  ModelRuntime,
  SessionManager,
  type AgentSession,
  type SessionEntry,
} from "@earendil-works/pi-coding-agent";
import { ChildSession } from "../domain/child-session.ts";
import { buildSubagentSpecFromBoundary } from "../domain/role-policy.ts";
import {
  THINKING_LEVELS,
  type ChildAgentSpec,
  type RunRequest,
  type RunnerContext,
  type SubagentParams,
  type SubagentSessionMeta,
  type Thinking,
} from "../domain/types.ts";
import { acquireSessionLock } from "./lock-registry.ts";
import { canonicalPath, comparePaths, resolveTargetCwd } from "./path-utils.ts";
import {
  collapseResumedSystemPromptExtension,
  createChildSettings,
  parseModelId,
  resolveProjectTrust,
  timingExtension,
} from "./pi-runtime.ts";

export const SUBAGENT_META_ENTRY_TYPE = "subagent_meta";
const THINKING_SET = new Set<string>(THINKING_LEVELS);
const HEADER_READ_CHUNK_BYTES = 4096;
const MAX_HEADER_SCAN_BYTES = 1024 * 1024;

/**
 * Thrown when a resume request fails *after* locating and validating a resumable session,
 * so the caller still receives the session ID in `content[1]` and `details.sessionId`.
 */
export class ResumableSessionError extends Error {
  constructor(
    message: string,
    readonly sessionId: string,
    readonly sessionFile: string,
  ) {
    super(message);
    this.name = "ResumableSessionError";
  }
}

interface StoredSubagentMeta extends SubagentSessionMeta {
  initialModel?: string;
  initialThinking?: Thinking;
}

interface ParsedResumeRecord {
  sessionFile: string;
  meta: StoredSubagentMeta;
  lastModel?: string;
  lastThinking?: Thinking;
  priorTurns: number;
  previousStatus: "ok" | "error" | "cancelled";
  interruptedPreviously: boolean;
}

function validateResumeId(raw: string): string {
  const id = raw.trim();
  if (!id) throw new Error("Subagent resume session ID must not be empty.");
  if (/[\\/\x00-\x1f\x7f]/.test(id) || id.includes("..")) {
    throw new Error(`Invalid subagent resume session ID: "${id}". Pass a bare session ID, not a path.`);
  }
  return id;
}

/** Read only the first line of a JSONL file using bounded chunks to avoid loading full transcripts. */
function readFirstLineBounded(filePath: string): string | undefined {
  let fd: number | undefined;
  try {
    fd = openSync(filePath, "r");
    const chunks: Buffer[] = [];
    let totalBytes = 0;
    const buf = Buffer.allocUnsafe(HEADER_READ_CHUNK_BYTES);
    while (totalBytes < MAX_HEADER_SCAN_BYTES) {
      const bytesRead = readSync(fd, buf, 0, buf.length, null);
      if (bytesRead <= 0) break;
      const slice = buf.subarray(0, bytesRead);
      const nl = slice.indexOf(0x0a);
      if (nl >= 0) {
        chunks.push(Buffer.from(slice.subarray(0, nl)));
        return Buffer.concat(chunks).toString("utf8").trim();
      }
      chunks.push(Buffer.from(slice));
      totalBytes += bytesRead;
    }
    if (totalBytes >= MAX_HEADER_SCAN_BYTES) return undefined;
    return Buffer.concat(chunks).toString("utf8").trim();
  } catch {
    return undefined;
  } finally {
    if (fd !== undefined) {
      try {
        closeSync(fd);
      } catch {
        // ignore close errors
      }
    }
  }
}

function parseStoredMeta(data: unknown): StoredSubagentMeta | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  const obj = data as Record<string, unknown>;
  if (obj.version !== 1 || obj.role !== "subagent") return undefined;
  if (obj.writeBoundary !== "writable" && obj.writeBoundary !== "strict-readonly") return undefined;
  if (typeof obj.originalCwd !== "string" || !obj.originalCwd.trim() || !isAbsolute(obj.originalCwd)) return undefined;
  const initialModel = typeof obj.initialModel === "string" && parseModelId(obj.initialModel)
    ? obj.initialModel
    : undefined;
  const initialThinking = typeof obj.initialThinking === "string" && THINKING_SET.has(obj.initialThinking)
    ? obj.initialThinking as Thinking
    : undefined;
  return {
    version: 1,
    role: "subagent",
    writeBoundary: obj.writeBoundary,
    originalCwd: obj.originalCwd,
    ...(initialModel ? { initialModel } : {}),
    ...(initialThinking ? { initialThinking } : {}),
  };
}

function verifyOriginalCwdUnchanged(savedCanonicalCwd: string, resumeId: string): string {
  if (!isAbsolute(savedCanonicalCwd)) {
    throw new Error(`Subagent session "${resumeId}" has a non-absolute saved cwd and cannot be resumed.`);
  }
  let stats;
  try {
    stats = statSync(savedCanonicalCwd);
  } catch {
    throw new Error(`Subagent session "${resumeId}" original cwd no longer exists: ${savedCanonicalCwd}`);
  }
  if (!stats.isDirectory()) {
    throw new Error(`Subagent session "${resumeId}" original cwd is no longer a directory: ${savedCanonicalCwd}`);
  }
  let resolvedNow: string;
  try {
    resolvedNow = realpathSync(savedCanonicalCwd);
  } catch {
    throw new Error(`Subagent session "${resumeId}" original cwd cannot be resolved: ${savedCanonicalCwd}`);
  }
  if (resolvedNow !== savedCanonicalCwd) {
    throw new Error(
      `Subagent session "${resumeId}" original cwd changed target (${savedCanonicalCwd} -> ${resolvedNow}); refusing resume.`,
    );
  }
  return resolvedNow;
}

function detectPreviousStatus(branch: SessionEntry[]): {
  previousStatus: "ok" | "error" | "cancelled";
  interruptedPreviously: boolean;
} {
  let lastMessage: Extract<SessionEntry, { type: "message" }>["message"] | undefined;
  const pendingToolCalls = new Set<string>();
  for (const entry of branch) {
    if (entry.type !== "message") continue;
    lastMessage = entry.message;
    if (entry.message.role === "assistant") {
      if (entry.message.stopReason === "error" || entry.message.stopReason === "aborted") {
        continue;
      }
      pendingToolCalls.clear();
      if (Array.isArray(entry.message.content)) {
        for (const block of entry.message.content) {
          if (block && typeof block === "object" && (block as { type?: unknown }).type === "toolCall") {
            const id = (block as { id?: unknown }).id;
            if (typeof id === "string") pendingToolCalls.add(id);
          }
        }
      }
    } else if (entry.message.role === "toolResult") {
      pendingToolCalls.delete(entry.message.toolCallId);
    }
  }
  if (!lastMessage) return { previousStatus: "ok", interruptedPreviously: false };
  if (lastMessage.role === "user" || pendingToolCalls.size > 0) {
    return { previousStatus: "cancelled", interruptedPreviously: true };
  }
  if (lastMessage.role === "assistant" && lastMessage.stopReason !== "stop") {
    return {
      previousStatus: lastMessage.stopReason === "aborted" ? "cancelled" : "error",
      interruptedPreviously: true,
    };
  }
  return { previousStatus: "ok", interruptedPreviously: false };
}

/**
 * Validate entry ID uniqueness, parent link integrity, and acyclicity, then return the active branch
 * (ending at the last appended entry, matching SessionManager's default leaf).
 */
function validateAndExtractActiveBranch(entries: SessionEntry[], resumeId: string): SessionEntry[] {
  const byId = new Map<string, SessionEntry>();
  for (const entry of entries) {
    const id = (entry as { id?: unknown }).id;
    if (typeof id !== "string" || !id) {
      throw new Error(`Subagent session "${resumeId}" is corrupted (entry missing id).`);
    }
    if (byId.has(id)) {
      throw new Error(`Subagent session "${resumeId}" is corrupted (duplicate entry id "${id}").`);
    }
    const parentId = (entry as { parentId?: unknown }).parentId;
    if (parentId !== null && parentId !== undefined && typeof parentId !== "string") {
      throw new Error(`Subagent session "${resumeId}" is corrupted (invalid parentId on "${id}").`);
    }
    byId.set(id, entry);
  }

  // Validate every parent reference exists and the entire graph is acyclic.
  const state = new Map<string, 1 | 2>(); // 1 = visiting, 2 = visited
  for (const id of byId.keys()) {
    let curr: string | null | undefined = id;
    const trail: string[] = [];
    while (curr != null) {
      const s = state.get(curr);
      if (s === 2) break;
      if (s === 1) {
        throw new Error(`Subagent session "${resumeId}" is corrupted (cycle detected at entry "${curr}").`);
      }
      const node = byId.get(curr);
      if (!node) {
        throw new Error(`Subagent session "${resumeId}" is corrupted (missing parent entry "${curr}").`);
      }
      state.set(curr, 1);
      trail.push(curr);
      curr = (node as { parentId?: string | null }).parentId;
    }
    for (const visited of trail) state.set(visited, 2);
  }

  if (entries.length === 0) return [];
  const branch: SessionEntry[] = [];
  let current: SessionEntry | undefined = entries[entries.length - 1];
  while (current) {
    branch.push(current);
    const nextParentId: string | null | undefined = (current as { parentId?: string | null }).parentId;
    current = nextParentId ? byId.get(nextParentId) : undefined;
  }
  branch.reverse();
  return branch;
}

/**
 * Read-only probe of `sessions/subagents/` for a single exact session ID.
 * Uses bounded header reads to locate the candidate file, then validates metadata,
 * tree integrity (unique IDs, valid parents, acyclic), and conversational history
 * before `SessionManager.open()` is ever invoked.
 */
function locateAndInspectSubagentSession(sessionDir: string, resumeId: string): ParsedResumeRecord {
  if (!existsSync(sessionDir)) {
    throw new Error(`Subagent session "${resumeId}" not found.`);
  }
  const canonicalDir = canonicalPath(sessionDir);
  const matches: string[] = [];
  for (const name of readdirSync(sessionDir)) {
    if (!name.endsWith(".jsonl")) continue;
    const candidate = join(sessionDir, name);
    let stats;
    try {
      stats = statSync(candidate);
    } catch {
      continue;
    }
    if (!stats.isFile() || stats.size === 0) continue;
    if (!comparePaths(canonicalDir, candidate).within) continue;
    const firstLine = readFirstLineBounded(candidate);
    if (!firstLine) continue;
    try {
      const header = JSON.parse(firstLine) as { type?: unknown; id?: unknown };
      if (header.type === "session" && header.id === resumeId) {
        matches.push(candidate);
      }
    } catch {
      continue;
    }
  }

  if (matches.length === 0) {
    throw new Error(`Subagent session "${resumeId}" not found or has no persisted history.`);
  }
  if (matches.length > 1) {
    throw new Error(`Subagent session "${resumeId}" matched multiple files; refusing ambiguous resume.`);
  }

  const sessionFile = matches[0];
  const raw = readFileSync(sessionFile, "utf8");
  const lines = raw.split("\n").filter((line) => line.trim().length > 0);
  if (lines.length < 2) {
    throw new Error(`Subagent session "${resumeId}" has no persisted messages and cannot be resumed.`);
  }

  const entries: SessionEntry[] = [];
  let meta: StoredSubagentMeta | undefined;
  let metaCount = 0;

  for (let i = 1; i < lines.length; i++) {
    let parsed: Record<string, unknown>;
    try {
      parsed = JSON.parse(lines[i]) as Record<string, unknown>;
    } catch {
      throw new Error(`Subagent session "${resumeId}" is corrupted (invalid JSONL entry).`);
    }
    if (parsed.type === "custom" && parsed.customType === SUBAGENT_META_ENTRY_TYPE) {
      metaCount += 1;
      if (metaCount > 1) {
        throw new Error(`Subagent session "${resumeId}" has duplicate subagent_meta entries; refusing resume.`);
      }
      const candidateMeta = parseStoredMeta(parsed.data);
      if (!candidateMeta) {
        throw new Error(`Subagent session "${resumeId}" has invalid subagent_meta and cannot be resumed.`);
      }
      meta = candidateMeta;
    }
    entries.push(parsed as unknown as SessionEntry);
  }

  if (!meta) {
    throw new Error(`Subagent session "${resumeId}" is missing valid subagent_meta and cannot be resumed.`);
  }

  const branch = validateAndExtractActiveBranch(entries, resumeId);
  let lastModel: string | undefined;
  let lastThinking: Thinking | undefined;
  let hasConversationMessage = false;
  let priorTurns = 0;

  for (const entry of branch) {
    if (entry.type === "model_change") {
      lastModel = `${entry.provider}/${entry.modelId}`;
    } else if (entry.type === "thinking_level_change" && THINKING_SET.has(entry.thinkingLevel)) {
      lastThinking = entry.thinkingLevel as Thinking;
    } else if (entry.type === "message") {
      const role = entry.message?.role;
      if (role === "user") priorTurns += 1;
      if (role === "user" || role === "assistant") {
        hasConversationMessage = true;
      }
      if (role === "assistant" && typeof entry.message.provider === "string" && typeof entry.message.model === "string") {
        lastModel = `${entry.message.provider}/${entry.message.model}`;
      }
    }
  }

  if (!hasConversationMessage) {
    throw new Error(`Subagent session "${resumeId}" has no persisted conversation messages and cannot be resumed.`);
  }

  const { previousStatus, interruptedPreviously } = detectPreviousStatus(branch);
  return {
    sessionFile,
    meta,
    lastModel: lastModel ?? meta.initialModel,
    lastThinking: lastThinking ?? meta.initialThinking,
    priorTurns,
    previousStatus,
    interruptedPreviously,
  };
}

export class ChildSessionRepository {
  async create(
    spec: ChildAgentSpec,
    request: RunRequest,
    ctx: RunnerContext,
    signal: AbortSignal | undefined,
    checkCancelled: () => void,
  ): Promise<ChildSession> {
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

    const sessionManager = SessionManager.create(targetCwd, spec.sessionDir);
    const sessionId = sessionManager.getSessionId();
    const releaseSessionLock = acquireSessionLock(sessionId, description);
    let session: AgentSession | undefined;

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

      if (spec.resumable && (spec.writeBoundary === "writable" || spec.writeBoundary === "strict-readonly")) {
        const meta: StoredSubagentMeta = {
          version: 1,
          role: "subagent",
          writeBoundary: spec.writeBoundary,
          originalCwd: canonicalPath(targetCwd),
          initialModel: `${model.provider}/${model.id}`,
          initialThinking: requestedThinking,
        };
        sessionManager.appendCustomEntry(SUBAGENT_META_ENTRY_TYPE, meta);
      }

      const created = await createAgentSession({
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
      session = created.session;
      checkCancelled();

      return new ChildSession({
        spec,
        boundary: {
          role: spec.role ?? "subagent",
          writeBoundary: spec.writeBoundary,
          cwd: targetCwd,
        },
        description,
        sameCwd,
        effectiveModel: `${model.provider}/${model.id}`,
        requestedThinking,
        effectiveThinking: session.thinkingLevel,
        session,
        sessionManager,
        resumed: false,
        turnNumber: 1,
        interruptedPreviously: false,
        releaseLocks: releaseSessionLock,
        parentCwd: ctx.cwd,
        parentModel,
      });
    } catch (error) {
      try {
        session?.dispose();
      } finally {
        releaseSessionLock();
      }
      throw error;
    }
  }

  async checkoutForResume(
    params: SubagentParams,
    ctx: RunnerContext,
    signal: AbortSignal | undefined,
    checkCancelled: () => void,
  ): Promise<ChildSession> {
    const resumeId = validateResumeId(params.resume ?? "");
    const description = params.description.trim();
    if (!description) throw new Error("Subagent description must not be empty.");
    if (!params.task.trim()) throw new Error("Subagent task must not be empty.");

    const releaseSessionLock = acquireSessionLock(resumeId, description);
    let session: AgentSession | undefined;
    let verifiedSessionFile: string | undefined;

    try {
      const agentDir = getAgentDir();
      const sessionDir = join(agentDir, "sessions", "subagents");
      const record = locateAndInspectSubagentSession(sessionDir, resumeId);
      verifiedSessionFile = record.sessionFile;

      // Enforce immutable writeBoundary (tri-state readOnly: omitted inherits, explicit mismatch fails).
      if (params.readOnly !== undefined) {
        const requestedBoundary = params.readOnly ? "strict-readonly" : "writable";
        if (requestedBoundary !== record.meta.writeBoundary) {
          throw new Error(
            `Cannot resume subagent session "${resumeId}" with readOnly=${params.readOnly}: original session is ${record.meta.writeBoundary}.`,
          );
        }
      }

      // Enforce immutable cwd (including rejecting symlink swaps on the original path).
      const originalCwd = verifyOriginalCwdUnchanged(record.meta.originalCwd, resumeId);
      if (params.cwd !== undefined) {
        const requestedCwd = resolveTargetCwd(ctx.cwd, params.cwd, "Subagent");
        if (!comparePaths(requestedCwd, originalCwd).same) {
          throw new Error(
            `Cannot resume subagent session "${resumeId}" in ${requestedCwd}: original session cwd is ${originalCwd}.`,
          );
        }
      }

      const targetCwd = originalCwd;
      const sameCwd = comparePaths(ctx.cwd, targetCwd).same;

      const modelName = params.model ?? record.lastModel;
      if (!modelName) {
        throw new Error(`Subagent session "${resumeId}" has no recorded model; specify model explicitly.`);
      }
      const parsedModel = parseModelId(modelName);
      if (!parsedModel) throw new Error("Model must use provider/model-id format.");

      const requestedThinking = params.thinking ?? record.lastThinking;
      if (!requestedThinking) {
        throw new Error(`Subagent session "${resumeId}" has no recorded thinking level; specify thinking explicitly.`);
      }

      const spec = buildSubagentSpecFromBoundary(record.meta.writeBoundary, params.task, agentDir);
      const projectTrusted = resolveProjectTrust(ctx.cwd, targetCwd, agentDir, ctx.isProjectTrusted());
      const settings = createChildSettings(targetCwd, agentDir, projectTrusted);

      const loader = new DefaultResourceLoader({
        cwd: targetCwd,
        agentDir,
        settingsManager: settings,
        noExtensions: true,
        noPromptTemplates: true,
        noThemes: true,
        extensionFactories: [...spec.extensionFactories, timingExtension, collapseResumedSystemPromptExtension],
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

      const sessionManager = SessionManager.open(record.sessionFile, sessionDir, targetCwd);
      if (sessionManager.getSessionId() !== resumeId) {
        throw new Error(`Subagent session "${resumeId}" header mismatch after open.`);
      }

      const opened = await createAgentSession({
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
      session = opened.session;
      checkCancelled();

      // Persist explicit overrides immediately (using effective thinking so future resumes match Pi's own persistence).
      const effectiveModel = `${model.provider}/${model.id}`;
      if (params.model !== undefined && effectiveModel !== record.lastModel) {
        sessionManager.appendModelChange(model.provider, model.id);
      }
      if (params.thinking !== undefined && session.thinkingLevel !== record.lastThinking) {
        sessionManager.appendThinkingLevelChange(session.thinkingLevel);
      }

      const parentModel = ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined;
      return new ChildSession({
        spec,
        boundary: {
          role: "subagent",
          writeBoundary: record.meta.writeBoundary,
          cwd: targetCwd,
        },
        description,
        sameCwd,
        effectiveModel,
        requestedThinking,
        effectiveThinking: session.thinkingLevel,
        session,
        sessionManager,
        resumed: true,
        turnNumber: record.priorTurns + 1,
        resumedFromStatus: record.previousStatus,
        interruptedPreviously: record.interruptedPreviously,
        releaseLocks: releaseSessionLock,
        parentCwd: ctx.cwd,
        parentModel,
      });
    } catch (error) {
      try {
        session?.dispose();
      } finally {
        releaseSessionLock();
      }
      if (verifiedSessionFile && !(error instanceof ResumableSessionError)) {
        const message = error instanceof Error ? error.message : String(error);
        throw new ResumableSessionError(message, resumeId, verifiedSessionFile);
      }
      throw error;
    }
  }
}

export const defaultSessionRepository = new ChildSessionRepository();
