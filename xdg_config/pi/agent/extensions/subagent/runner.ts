import { isAbsolute, join, relative, resolve } from "node:path";
import { existsSync, realpathSync, statSync } from "node:fs";
import type { Usage } from "@earendil-works/pi-ai";
import {
  createAgentSession, createCodemodeExtension, DefaultResourceLoader, getAgentDir, ModelRuntime,
  ProjectTrustStore, SessionManager, SettingsManager,
  type AgentSession, type ExtensionFactory, type ExtensionToolContext, type SessionEntry,
} from "@earendil-works/pi-coding-agent";

export type Thinking = NonNullable<ExtensionToolContext["thinkingLevel"]>;
export const THINKING_LEVELS = Object.keys({
  off: true, minimal: true, low: true, medium: true, high: true, xhigh: true, max: true,
} satisfies Record<Thinking, true>) as Thinking[];

export function parseModelId(modelName: string): { provider: string; modelId: string } | undefined {
  const separator = modelName.indexOf("/");
  if (separator <= 0 || separator === modelName.length - 1) return undefined;
  return { provider: modelName.slice(0, separator), modelId: modelName.slice(separator + 1) };
}

export function failureResult(
  status: "error" | "cancelled",
  text: string,
  ctx: Pick<ExtensionToolContext, "cwd" | "model">,
  options?: { startedAt?: number; readOnly?: boolean },
): Result {
  const startedAt = options?.startedAt ?? Date.now();
  return {
    content: [{ type: "text", text: bounded(text, MAX_HANDOFF_BYTES) }],
    details: {
      status,
      startedAt,
      durationMs: Date.now() - startedAt,
      activity: status === "cancelled" ? "Cancelled" : "Failed",
      calls: [],
      omitted: 0,
      running: 0,
      ...(options?.readOnly ? { readOnly: true } : {}),
      parentCwd: ctx.cwd,
      effectiveCwd: ctx.cwd,
      parentModel: ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined,
    },
    isError: true,
  };
}
export interface RunOptions {
  tools?: string[];
  excludeTools?: string[];
  systemPrompt?: string;
  extensionFactories?: ExtensionFactory[];
  bindExtensions?: boolean;
  extensionShutdownTimeoutMs?: number;
  sessionDir?: string;
  sessionNamePrefix?: string;
  errorLabel?: string;
}
export interface Request {
  description: string;
  task: string;
  model?: string;
  thinking?: Thinking;
  readOnly?: boolean;
  cwd?: string;
}
export interface Activity {
  id: string;
  parentId?: string;
  kind?: "thinking";
  name: string;
  args: string;
  error?: string;
  argsTruncated?: boolean;
  codeLines?: number;
  thinkingTruncated?: boolean;
  status: "running" | "ok" | "error" | "cancelled";
  startedAt: number;
  durationMs?: number;
}
export interface Details {
  status: "running" | "ok" | "error" | "cancelled";
  startedAt: number;
  durationMs?: number;
  sessionFile?: string;
  activity: string;
  calls: Activity[];
  omitted: number;
  running: number;
  toolCount?: number;
  usage?: Usage;
  readOnly?: boolean;
  parentCwd?: string;
  effectiveCwd?: string;
  parentModel?: string;
  effectiveModel?: string;
  requestedThinking?: Thinking;
  effectiveThinking?: Thinking;
}
export interface Result {
  content: { type: "text"; text: string }[];
  details: Details;
  isError?: boolean;
  usage?: Usage;
}

// Bounds apply to persisted UI metadata as well as the collapsed display.
const MAX_CALLS = 64;
const MAX_ARGS = 2048;
const MAX_ERROR_CHARS = 240;
const MAX_ERROR_LINES = 3;
const MAX_THINKING_BYTES = 4 * 1024;
export const MAX_HANDOFF_BYTES = 24_000;
export const ARGS_TRUNCATED_SUFFIX = "… [arguments shortened; see child session]";
const EXTENSION_SHUTDOWN_TIMEOUT_MS = 5_000;

function extractToolError(result: unknown): string | undefined {
  let raw = "";
  if (typeof result === "string") {
    raw = result;
  } else if (result instanceof Error) {
    raw = result.message;
  } else if (result && typeof result === "object") {
    const obj = result as { content?: unknown; message?: unknown };
    if (Array.isArray(obj.content)) {
      raw = obj.content
        .filter((part): part is { type: "text"; text: string } =>
          Boolean(part) && typeof part === "object" && (part as { type?: unknown }).type === "text" && typeof (part as { text?: unknown }).text === "string",
        )
        .map((part) => part.text)
        .join("\n");
    } else if (typeof obj.message === "string") {
      raw = obj.message;
    }
  }
  const lines = raw
    .replace(/\r\n?/g, "\n")
    .split("\n")
    .map((line) => line.trimEnd())
    .filter((line) => line.trim().length > 0);
  if (lines.length === 0) return undefined;
  const limitedLines = lines.slice(0, MAX_ERROR_LINES).join("\n");
  const hadMoreLines = lines.length > MAX_ERROR_LINES;
  const chars: string[] = [];
  let clipped = false;
  for (const ch of limitedLines) {
    if (chars.length >= MAX_ERROR_CHARS) {
      clipped = true;
      break;
    }
    chars.push(ch);
  }
  const summary = chars.join("").trimEnd();
  if (!summary) return undefined;
  return clipped || hadMoreLines ? `${summary}…` : summary;
}

function fitJsonString(value: string, suffix: string, maxJsonLen: number): string {
  if (value.length <= maxJsonLen && JSON.stringify(value).length <= maxJsonLen) return value;
  const suffixJsonLen = JSON.stringify(suffix).length;
  const maxPrefixChars = maxJsonLen - suffixJsonLen;
  if (maxPrefixChars <= 0) return "";
  const chars: string[] = [];
  for (const ch of value) {
    chars.push(ch);
    if (chars.length >= maxPrefixChars) break;
  }
  let lo = 0;
  let hi = chars.length;
  while (lo < hi) {
    const mid = Math.ceil((lo + hi) / 2);
    const candidate = `${chars.slice(0, mid).join("")}${suffix}`;
    if (JSON.stringify(candidate).length <= maxJsonLen) lo = mid;
    else hi = mid - 1;
  }
  return `${chars.slice(0, lo).join("")}${suffix}`;
}

function serializeToolArgs(rawArgs: unknown): { args: string; truncated: boolean; codeLines?: number } {
  const codeLines = rawArgs && typeof rawArgs === "object" && !Array.isArray(rawArgs) && typeof (rawArgs as Record<string, unknown>).code === "string"
    ? (rawArgs as Record<string, unknown>).code === "" ? 0 : ((rawArgs as Record<string, unknown>).code as string).split(/\r?\n/).length
    : undefined;
  const raw = JSON.stringify(rawArgs) ?? "";
  if (raw.length <= MAX_ARGS) return { args: raw, truncated: false, codeLines };

  const suffix = ARGS_TRUNCATED_SUFFIX;
  // Preserve valid JSON and key summary fields (path, command, pattern, etc.) within MAX_ARGS after escaping.
  if (rawArgs && typeof rawArgs === "object" && !Array.isArray(rawArgs)) {
    const obj = rawArgs as Record<string, unknown>;
    const priorityKeys = new Set(["path", "file_path", "command", "pattern", "offset", "limit", "toolSummary"]);
    const compact: Record<string, unknown> = {};
    let currentLen = 2; // "{}"
    let hasKeys = false;

    const trySet = (key: string, value: unknown, valueBudget: number): boolean => {
      const keyOverhead = JSON.stringify(key).length + 1 + (hasKeys ? 1 : 0); // "k": + optional comma
      const maxValJson = Math.min(valueBudget, MAX_ARGS - currentLen - keyOverhead);
      if (maxValJson < 2) return false;
      let nextVal: unknown = value;
      if (typeof value === "string") {
        nextVal = fitJsonString(value, suffix, maxValJson);
      } else {
        const serialized = JSON.stringify(value);
        if (serialized === undefined) return false;
        if (serialized.length > maxValJson) {
          nextVal = fitJsonString(serialized, suffix, maxValJson);
        }
      }
      const nextSerialized = JSON.stringify(nextVal);
      if (nextSerialized === undefined || currentLen + keyOverhead + nextSerialized.length > MAX_ARGS) {
        return false;
      }
      compact[key] = nextVal;
      currentLen += keyOverhead + nextSerialized.length;
      hasKeys = true;
      return true;
    };

    for (const [k, v] of Object.entries(obj)) {
      if (priorityKeys.has(k)) {
        trySet(k, v, 512);
      }
    }
    const otherEntries = Object.entries(obj).filter(([k]) => !priorityKeys.has(k));
    const remainingKeys = otherEntries.length;
    if (remainingKeys > 0) {
      for (let i = 0; i < remainingKeys; i++) {
        const [k, v] = otherEntries[i];
        const left = remainingKeys - i;
        const budget = Math.floor((MAX_ARGS - currentLen) / left);
        trySet(k, v, budget);
      }
    }
    const candidate = JSON.stringify(compact);
    if (candidate.length <= MAX_ARGS && hasKeys) {
      return { args: candidate, truncated: true, codeLines };
    }
  }

  return { args: `${raw.slice(0, Math.max(0, MAX_ARGS - suffix.length))}${suffix}`, truncated: true, codeLines };
}

const WRITE_TOOLS = ["read", "write", "edit", "bash", "codemode"];
export const READ_ONLY_TOOLS = ["read", "grep", "find", "ls", "codemode"];

function handoffPrompt(readOnly: boolean): string {
  const intro = readOnly
    ? "You are a fresh, one-shot read-only child agent. Complete only the assigned task in the working directory without modifying files or running shell commands. You cannot see the parent conversation. Follow applicable project guidance and skills, but do not delegate or launch other agents."
    : "You are a fresh, one-shot child agent. Complete only the assigned task in the working directory. You cannot see the parent conversation. Follow applicable project guidance and skills, but do not delegate or launch other agents. This is context isolation, not a sandbox. Do not make unrelated changes or revert other people's work.";
  const tools = readOnly
    ? "You have only read, grep, find, ls, and codemode tools. Prefer a single codemode script when batching multiple reads or searches. Parent extensions, MCP tools, write/edit/bash tools, and extension-registered dynamic providers (such as classifier or image models not in static config) are unavailable even if mentioned in inherited guidance or skills."
    : "You have only read, write, edit, bash, and codemode tools. Prefer a single codemode script when batching multiple reads, searches, or tool calls. Parent extensions, MCP tools, and extension-registered dynamic providers (such as classifier or image models not in static config) are unavailable even if mentioned in inherited guidance or skills.";
  return `${intro}

${tools}

Follow the deliverable and output format specified in the task. If it requests strict output such as JSON, return only that output: no Markdown fences, preamble, extra sections or trailing commentary. Do not impose a compact/continuation template unless requested.

When no output format is specified, return a concise, outcome-first handoff: give the direct answer or achieved outcome, then only the evidence, validation results, uncertainties, blockers and genuine remaining work needed by the parent. Use headings only when helpful; omit empty sections and do not repeat the task. Preserve relevant exact file paths, symbols and important errors. Distinguish verified facts from inference and unverified claims.

Always keep the final response under ${MAX_HANDOFF_BYTES} UTF-8 bytes, ideally under 1200 words or 6000 characters. Do not return raw thinking, transcripts or long command output. Do not report runtime thinking-level adjustments; the tool records them separately.`;
}

function canonicalPath(dir: string): string {
  try {
    return realpathSync(dir);
  } catch {
    return resolve(dir);
  }
}

function comparePaths(base: string, target: string): { same: boolean; within: boolean } {
  const rel = relative(canonicalPath(base), canonicalPath(target));
  if (!rel) return { same: true, within: false };
  return { same: false, within: !isAbsolute(rel) && !/^\.\.(?:[\\/]|$)/.test(rel) };
}

function resolveTargetCwd(parentCwd: string, requested?: string): string {
  if (requested === undefined) return parentCwd;
  const raw = requested.trim();
  if (!raw) throw new Error("Subagent cwd must not be empty.");
  const target = resolve(parentCwd, raw);
  let stats;
  try {
    stats = statSync(target);
  } catch {
    throw new Error(`Subagent cwd does not exist: ${target}`);
  }
  if (!stats.isDirectory()) throw new Error(`Subagent cwd is not a directory: ${target}`);
  return target;
}

function resolveProjectTrust(parentCwd: string, targetCwd: string, agentDir: string, parentTrusted: boolean): boolean {
  const { same, within } = comparePaths(parentCwd, targetCwd);
  if (same) return parentTrusted;
  const stored = existsSync(join(agentDir, "trust.json")) ? new ProjectTrustStore(agentDir).get(targetCwd) : null;
  if (stored !== null) return stored;
  return within ? parentTrusted : false;
}

export function bounded(text: string, bytes: number): string {
  if (Buffer.byteLength(text, "utf8") <= bytes) return text;
  const suffix = "… [shortened; see child session if available]";
  const limit = Math.max(0, bytes - Buffer.byteLength(suffix, "utf8"));
  let used = 0;
  let end = 0;
  for (const ch of text) {
    const len = Buffer.byteLength(ch, "utf8");
    if (used + len > limit) break;
    used += len;
    end += ch.length;
  }
  return text.slice(0, end) + suffix;
}

// Match Pi's session statistics: use all persisted entries, not the current context
// or streaming events, which can omit failed retries or double-count compaction.
export function sessionUsage(entries: SessionEntry[]): Usage | undefined {
  let total: Usage | undefined;
  for (const entry of entries) {
    const usage = entry.type === "message" && (entry.message.role === "assistant" || entry.message.role === "toolResult")
      ? entry.message.usage
      : entry.type === "usage" || entry.type === "compaction" || entry.type === "branch_summary" ? entry.usage : undefined;
    if (!usage) continue;
    if (!total) {
      total = { ...usage, cost: { ...usage.cost } };
      continue;
    }
    for (const key of ["input", "output", "cacheRead", "cacheWrite", "totalTokens"] as const) total[key] += usage[key];
    for (const key of ["cacheWrite1h", "reasoning"] as const) {
      if (usage[key] !== undefined) total[key] = (total[key] ?? 0) + usage[key];
    }
    for (const key of ["input", "output", "cacheRead", "cacheWrite", "total"] as const) total.cost[key] += usage.cost[key];
  }
  return total;
}

export async function runSubagent(
  request: Request,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: Pick<ExtensionToolContext, "cwd" | "model" | "thinkingLevel" | "isProjectTrusted">,
  runOptions?: RunOptions,
): Promise<Result> {
  const label = runOptions?.errorLabel ?? "Subagent";
  const details: Details = {
    status: "running", startedAt: Date.now(), activity: "Starting child…", calls: [], omitted: 0, running: 0,
  };
  const active = new Set<string>();
  const thoughts = new Map<number, { startedAt: number; call?: Activity }>();
  let thoughtId = 0;
  const addActivity = (call: Activity) => {
    details.calls.push(call);
    while (details.calls.length > MAX_CALLS) {
      const completed = details.calls.findIndex((item) => item.status !== "running");
      const removeIdx = completed < 0 ? 0 : completed;
      const [removed] = details.calls.splice(removeIdx, 1);
      details.omitted++;
      if (removed && removed.status !== "running") {
        for (let i = details.calls.length - 1; i >= 0; i--) {
          const item = details.calls[i];
          if (item.parentId === removed.id && item.status !== "running") {
            details.calls.splice(i, 1);
            details.omitted++;
          }
        }
      }
    }
  };
  let child: AgentSession | undefined;
  let manager: SessionManager | undefined;
  let unsubscribe: (() => void) | undefined;
  let extensionsBindingStarted = false;
  let cancelled = signal?.aborted ?? false;
  let abortPromise: Promise<void> | undefined;
  let abortError: unknown;
  const cancel = () => {
    cancelled = true;
    details.activity = "Stopping child…";
    // agent_start retries this after prompt's asynchronous preflight if the first abort was idle.
    if (child) abortPromise = child.abort().catch((error: unknown) => { abortError = error; });
  };
  const checkCancelled = () => { if (cancelled) throw new Error("Subagent cancelled."); };
  const snapshot = (): Details => ({
    ...details,
    calls: details.calls.map((call) => ({ ...call })),
    ...(details.usage ? { usage: { ...details.usage, cost: { ...details.usage.cost } } } : {}),
  });
  const update = () => onUpdate?.({ content: [], details: snapshot() });
  signal?.addEventListener("abort", cancel, { once: true });
  // Also drives Elapsed while no tokens or tool events arrive; bounded to four updates/second.
  const timer = setInterval(update, 250);
  timer.unref();
  let text = "";
  let usage: Usage | undefined;
  const readOnly = request.readOnly === true;
  if (readOnly) details.readOnly = true;
  let sameCwd = true;
  try {
    checkCancelled();
    const description = request.description.trim();
    if (!description) throw new Error("Subagent description must not be empty.");
    if (!request.task.trim()) throw new Error("Subagent task must not be empty.");
    details.parentCwd = ctx.cwd;
    const targetCwd = resolveTargetCwd(ctx.cwd, request.cwd);
    sameCwd = comparePaths(ctx.cwd, targetCwd).same;
    details.effectiveCwd = sameCwd ? ctx.cwd : targetCwd;
    details.parentModel = ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined;
    const modelName = request.model ?? details.parentModel;
    if (!modelName) throw new Error("No parent model selected; refusing a fallback model.");
    const parsedModel = parseModelId(modelName);
    if (!parsedModel) throw new Error("Model must use provider/model-id format.");
    const thinking = request.thinking ?? ctx.thinkingLevel;
    if (!thinking) throw new Error("No parent or requested thinking level; refusing an implicit default.");
    details.requestedThinking = thinking;
    const agentDir = getAgentDir();
    const options = { projectTrusted: resolveProjectTrust(ctx.cwd, targetCwd, agentDir, ctx.isProjectTrusted()) };
    const source = SettingsManager.create(targetCwd, agentDir, options);
    // Preserve scope/trust and survive loader.reload(), without writing user settings.
    const stored = {
      global: JSON.stringify({ ...source.getGlobalSettings(), cacheWarming: "off" }),
      project: JSON.stringify(source.getProjectSettings()),
    };
    const settings = SettingsManager.fromStorage({ withLock(scope, fn) {
      const next = fn(stored[scope]);
      if (next !== undefined) stored[scope] = next;
    } }, options);
    const loader = new DefaultResourceLoader({
      cwd: targetCwd, agentDir, settingsManager: settings,
      noExtensions: true, noPromptTemplates: true, noThemes: true,
      extensionFactories: runOptions?.extensionFactories ?? [createCodemodeExtension()],
      appendSystemPromptOverride: (base) => [...base, runOptions?.systemPrompt ?? handoffPrompt(readOnly)],
    });
    await loader.reload();
    checkCancelled();
    const runtime = await ModelRuntime.create({
      authPath: join(agentDir, "auth.json"), modelsPath: join(agentDir, "models.json"), signal,
    });
    checkCancelled();
    const model = runtime.getModel(parsedModel.provider, parsedModel.modelId);
    if (!model) throw new Error(`Child cannot resolve ${modelName} from configured providers. Dynamic parent providers/routers are not inherited.`);
    details.effectiveModel = `${model.provider}/${model.id}`;
    manager = SessionManager.create(targetCwd, runOptions?.sessionDir ?? join(agentDir, "sessions", "subagents"));
    ({ session: child } = await createAgentSession({
      cwd: targetCwd, agentDir, modelRuntime: runtime, model, thinkingLevel: thinking,
      settingsManager: settings, resourceLoader: loader, sessionManager: manager,
      tools: runOptions?.tools ?? (readOnly ? READ_ONLY_TOOLS : WRITE_TOOLS),
      excludeTools: runOptions?.excludeTools ?? ["subagent", "oracle"],
    }));
    details.effectiveThinking = child.thinkingLevel;
    checkCancelled();
    if (runOptions?.bindExtensions) {
      extensionsBindingStarted = true;
      await child.bindExtensions({});
      checkCancelled();
    }
    child.setSessionName(`${runOptions?.sessionNamePrefix ?? "Subagent"}: ${description}`);
    unsubscribe = child.subscribe((event) => {
      if (event.type === "agent_start" && cancelled) cancel();
      const sessionFile = manager?.getSessionFile();
      if (sessionFile && existsSync(sessionFile)) details.sessionFile = sessionFile;
      if (event.type === "message_start" && event.message.role === "assistant" && !cancelled) {
        thoughts.clear();
      }
      if (event.type === "message_update" && !cancelled) {
        const delta = event.assistantMessageEvent;
        if (delta.type === "thinking_start") thoughts.set(delta.contentIndex, { startedAt: Date.now() });
        if (delta.type === "thinking_delta" && delta.delta) {
          const thought = thoughts.get(delta.contentIndex) ?? { startedAt: Date.now() };
          thoughts.set(delta.contentIndex, thought);
          if (!thought.call) {
            thought.call = { id: `thinking-${++thoughtId}`, kind: "thinking", name: "Thinking", args: "", status: "running", startedAt: thought.startedAt };
            addActivity(thought.call);
          }
          if (!thought.call.thinkingTruncated) {
            let bytes = Buffer.byteLength(thought.call.args, "utf8");
            // Keep a prefix without splitting UTF-8 characters; stop retaining later deltas once full.
            for (const character of delta.delta) {
              bytes += Buffer.byteLength(character, "utf8");
              if (bytes > MAX_THINKING_BYTES) {
                thought.call.thinkingTruncated = true;
                break;
              }
              thought.call.args += character;
            }
          }
        }
        if (delta.type === "thinking_end") {
          const call = thoughts.get(delta.contentIndex)?.call;
          if (call) {
            call.status = "ok";
            call.durationMs = Date.now() - call.startedAt;
          }
          thoughts.delete(delta.contentIndex);
        }
      }
      if (event.type === "message_end" && event.message.role === "assistant" && !cancelled) {
        for (const { call } of thoughts.values()) {
          if (call?.status === "running") {
            call.status = ["stop", "toolUse"].includes(event.message.stopReason) ? "ok" : "error";
            call.durationMs = Date.now() - call.startedAt;
          }
        }
      }
      if (event.type === "message_update" && !cancelled && !active.size) {
        const type = event.assistantMessageEvent.type;
        if (type.startsWith("thinking")) details.activity = type === "thinking_end" ? "Waiting for model…" : "Thinking";
        else if (type.startsWith("text")) details.activity = "Writing…";
        else if (type.startsWith("toolcall")) details.activity = "Preparing tool call…";
      }
      if (event.type === "tool_execution_start") {
        active.add(event.toolCallId);
        details.running = active.size;
        details.toolCount = (details.toolCount ?? 0) + 1;
        const { args, truncated, codeLines } = serializeToolArgs(event.args);
        const parentId = "parentToolCallId" in event && typeof event.parentToolCallId === "string"
          ? event.parentToolCallId
          : undefined;
        addActivity({
          id: event.toolCallId,
          ...(parentId ? { parentId } : {}),
          name: event.toolName,
          args,
          ...(truncated ? { argsTruncated: true } : {}),
          ...(codeLines !== undefined ? { codeLines } : {}),
          status: "running",
          startedAt: Date.now(),
        });
        if (!cancelled) details.activity = `Running ${active.size} tool${active.size === 1 ? "" : "s"}…`;
        if (!parentId && child) details.usage = sessionUsage(child.sessionManager.getEntries());
      }
      if (event.type === "tool_execution_end") {
        active.delete(event.toolCallId);
        details.running = active.size;
        const call = details.calls.find((item) => !item.kind && item.id === event.toolCallId);
        if (call) {
          call.status = cancelled ? "cancelled" : event.isError ? "error" : "ok";
          call.durationMs = event.durationMs ?? Date.now() - call.startedAt;
          if (!cancelled && event.isError) {
            const errorSummary = extractToolError(event.result);
            if (errorSummary) call.error = errorSummary;
          }
        }
        if (!cancelled) details.activity = active.size ? `Running ${active.size} tool${active.size === 1 ? "" : "s"}…` : "Waiting for model…";
      }
      if (event.type === "turn_end" && child) {
        details.usage = sessionUsage(child.sessionManager.getEntries());
      }
      if (event.type === "auto_retry_start" && !cancelled) {
        details.activity = `Retrying (${event.attempt}/${event.maxAttempts})…`;
        if (child) details.usage = sessionUsage(child.sessionManager.getEntries());
      }
      if (event.type === "auto_retry_end" && !cancelled) details.activity = "Waiting for model…";
      if (event.type === "compaction_start" && !cancelled) details.activity = "Compacting child context…";
      if (event.type === "compaction_end" && !cancelled) {
        details.activity = "Waiting for model…";
        if (child) details.usage = sessionUsage(child.sessionManager.getEntries());
      }
    });
    details.activity = "Waiting for model…";
    update();
    // prompt awaits retries, compaction and continuation, unlike a single agent_end event.
    await child.prompt(request.task);
    await child.waitForIdle();
    checkCancelled();
    // Pi removes failed/length responses from model context; the persisted branch still has them.
    const entry = child.sessionManager.getBranch().findLast((entry) => entry.type === "message" && entry.message.role === "assistant");
    const last = entry?.type === "message" ? entry.message : undefined;
    if (!last || last.role !== "assistant") throw new Error("Child ended without an assistant handoff.");
    if (last.stopReason !== "stop") throw new Error(`Child ended with ${last.stopReason}: ${last.errorMessage ?? "handoff may be incomplete"}`);
    text = child.getLastAssistantText()?.trim() ?? "";
    if (!text) throw new Error("Child returned an empty handoff.");
    if (Buffer.byteLength(text, "utf8") > MAX_HANDOFF_BYTES) {
      throw new Error(`Child handoff exceeds ${MAX_HANDOFF_BYTES} bytes; it was saved but not returned in full. Read the child session for the complete result.`);
    }
    details.status = "ok";
  } catch (error) {
    details.status = cancelled ? "cancelled" : "error";
    text = cancelled ? `${label} cancelled.` : `${label} failed: ${bounded(error instanceof Error ? error.message : String(error), 16_000)}`;
    if (!readOnly) {
      text += sameCwd
        ? "\nThe shared working directory may contain partial changes; no rollback was performed."
        : "\nThe target working directory may contain partial changes; no rollback was performed.";
    }
  } finally {
    signal?.removeEventListener("abort", cancel);
    clearInterval(timer);
    // Do not return while cooperative tools are still running, even on failure.
    if (child) {
      await child.abort().catch((error: unknown) => { abortError = error; });
      await abortPromise;
      unsubscribe?.();
      usage = sessionUsage(child.sessionManager.getEntries());
      if (usage) details.usage = usage;
      if (extensionsBindingStarted) {
        const shutdown = child.extensionRunner?.emit({ type: "session_shutdown", reason: "quit" }).catch(() => {});
        if (shutdown) {
          const timeoutMs = runOptions?.extensionShutdownTimeoutMs ?? EXTENSION_SHUTDOWN_TIMEOUT_MS;
          let shutdownTimer: ReturnType<typeof setTimeout> | undefined;
          await Promise.race([
            shutdown,
            new Promise<void>((resolve) => {
              shutdownTimer = setTimeout(resolve, timeoutMs);
              shutdownTimer.unref();
            }),
          ]);
          if (shutdownTimer) clearTimeout(shutdownTimer);
        }
      }
      child.dispose();
    }
    const sessionFile = manager?.getSessionFile();
    if (sessionFile && existsSync(sessionFile)) details.sessionFile = sessionFile;
    if (abortError) {
      details.status = "error";
      text += `\nChild shutdown failed: ${bounded(String(abortError), 2000)}`;
    }
    details.durationMs = Date.now() - details.startedAt;
    details.activity = details.status === "ok" ? "Complete" : details.status === "cancelled" ? "Cancelled" : "Failed";
    details.running = 0;
    for (const call of details.calls) {
      if (call.status === "running") {
        call.status = details.status === "cancelled" ? "cancelled" : "error";
        call.durationMs = Date.now() - call.startedAt;
      }
    }
  }
  if (Buffer.byteLength(text) > MAX_HANDOFF_BYTES) {
    details.status = "error";
    details.activity = "Failed";
    text = `${label} failed: returned content exceeds ${MAX_HANDOFF_BYTES} bytes.\n${bounded(text, 20_000)}`;
  }
  if (details.status !== "ok" && details.sessionFile) text += `\nChild session: ${details.sessionFile}`;
  return { content: [{ type: "text", text: bounded(text, MAX_HANDOFF_BYTES) }], details: snapshot(), isError: details.status !== "ok", ...(usage ? { usage } : {}) };
}
