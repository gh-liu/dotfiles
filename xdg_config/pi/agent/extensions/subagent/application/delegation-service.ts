import { getAgentDir, type ExtensionToolContext } from "@earendil-works/pi-coding-agent";
import { bounded, MAX_ERROR_BODY_BYTES, MAX_HANDOFF_BYTES } from "../domain/bounds.ts";
import { formatSessionIdNote } from "../domain/handoff.ts";
import { buildSubagentSpec } from "../domain/role-policy.ts";
import type {
  ChildAgentSpec,
  Result,
  RunRequest,
  RunnerContext,
  SubagentParams,
  WriteBoundary,
} from "../domain/types.ts";
import { resolveRoleConfig } from "../infrastructure/role-settings.ts";
import { defaultSessionRepository, ResumableSessionError } from "../infrastructure/session-repository.ts";

export function failureResult(
  status: "error" | "cancelled",
  text: string,
  ctx: Pick<ExtensionToolContext, "cwd" | "model">,
  options?: {
    startedAt?: number;
    writeBoundary?: WriteBoundary;
    uiBadge?: string;
    resumed?: boolean;
    sessionId?: string;
    sessionFile?: string;
  },
): Result {
  const startedAt = options?.startedAt ?? Date.now();
  const content: { type: "text"; text: string }[] = [{ type: "text", text: bounded(text, MAX_HANDOFF_BYTES) }];
  if (options?.sessionId) {
    content.push({ type: "text", text: formatSessionIdNote(options.sessionId) });
  }
  return {
    content,
    details: {
      status,
      startedAt,
      durationMs: Date.now() - startedAt,
      activity: status === "cancelled" ? "Cancelled" : "Failed",
      entries: [],
      omitted: 0,
      running: 0,
      ...(options?.writeBoundary ? { writeBoundary: options.writeBoundary } : {}),
      ...(options?.uiBadge ? { uiBadge: options.uiBadge } : {}),
      ...(options?.resumed ? { resumed: true } : {}),
      ...(options?.sessionId ? { sessionId: options.sessionId } : {}),
      ...(options?.sessionFile ? { sessionFile: options.sessionFile } : {}),
      parentCwd: ctx.cwd,
      effectiveCwd: ctx.cwd,
      parentModel: ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined,
    },
    isError: true,
  };
}

export async function runChildSession(
  spec: ChildAgentSpec,
  request: RunRequest,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: RunnerContext,
): Promise<Result> {
  const startedAt = Date.now();
  const checkCancelled = () => {
    if (signal?.aborted) throw new Error(`${spec.label} cancelled.`);
  };

  let child;
  try {
    checkCancelled();
    child = await defaultSessionRepository.create(spec, request, ctx, signal, checkCancelled);
  } catch (error) {
    const cancelled = signal?.aborted ?? false;
    const reason = bounded(error instanceof Error ? error.message : String(error), MAX_ERROR_BODY_BYTES);
    const text = cancelled ? `${spec.label} cancelled.` : `${spec.label} failed: ${reason}`;
    return failureResult(cancelled ? "cancelled" : "error", text, ctx, {
      startedAt,
      writeBoundary: spec.writeBoundary,
      uiBadge: spec.uiBadge,
    });
  }

  try {
    return await child.runTurn(spec.promptText, signal, onUpdate, startedAt);
  } finally {
    await child.close();
  }
}

export async function runSubagentDelegation(
  params: SubagentParams,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: RunnerContext,
): Promise<Result> {
  const startedAt = Date.now();
  const isResume = params.resume !== undefined;

  if (signal?.aborted) {
    const writeBoundary = isResume
      ? undefined
      : params.readOnly === true ? "strict-readonly" : "writable";
    const uiBadge = !isResume && params.readOnly === true ? "Read-only" : undefined;
    return failureResult("cancelled", "Subagent cancelled.", ctx, {
      startedAt,
      writeBoundary,
      uiBadge,
      resumed: isResume,
    });
  }

  if (isResume) {
    const checkCancelled = () => {
      if (signal?.aborted) throw new Error("Subagent cancelled.");
    };
    let child;
    try {
      checkCancelled();
      child = await defaultSessionRepository.checkoutForResume(params, ctx, signal, checkCancelled);
    } catch (error) {
      const cancelled = signal?.aborted ?? false;
      const reason = bounded(error instanceof Error ? error.message : String(error), MAX_ERROR_BODY_BYTES);
      const text = cancelled ? "Subagent cancelled." : `Subagent failed: ${reason}`;
      const resumable = error instanceof ResumableSessionError ? error : undefined;
      return failureResult(cancelled ? "cancelled" : "error", text, ctx, {
        startedAt,
        resumed: true,
        ...(resumable ? { sessionId: resumable.sessionId, sessionFile: resumable.sessionFile } : {}),
      });
    }

    try {
      return await child.runTurn(params.task, signal, onUpdate, startedAt);
    } finally {
      await child.close();
    }
  }

  const writeBoundary = params.readOnly === true ? "strict-readonly" : "writable";
  const uiBadge = params.readOnly === true ? "Read-only" : undefined;
  try {
    const config = resolveRoleConfig("subagent", ctx.cwd, getAgentDir(), ctx.isProjectTrusted());
    const request: SubagentParams = {
      ...params,
      model: params.model ?? config.model,
      thinking: params.thinking ?? config.thinkingLevel,
    };
    return runChildSession(buildSubagentSpec(request), request, signal, onUpdate, ctx);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return failureResult("error", `Subagent failed: ${message}`, ctx, {
      startedAt,
      writeBoundary,
      uiBadge,
    });
  }
}
