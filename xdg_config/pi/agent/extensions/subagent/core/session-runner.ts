import type { Usage } from "@earendil-works/pi-ai";
import type { AgentSession, ExtensionToolContext, SessionManager } from "@earendil-works/pi-coding-agent";
import type { ChildAgentSpec, Result, RunRequest, RunnerContext, WriteBoundary } from "../types.ts";
import { bounded, formatBoundedError, MAX_ERROR_BODY_BYTES, MAX_HANDOFF_BYTES } from "./bounds.ts";
import { prepareChildSession } from "./environment.ts";
import { SessionTelemetry, sessionUsage } from "./telemetry.ts";

const DEFAULT_EXTENSION_SHUTDOWN_TIMEOUT_MS = 5_000;
const UPDATE_INTERVAL_MS = 250;

export function failureResult(
  status: "error" | "cancelled",
  text: string,
  ctx: Pick<ExtensionToolContext, "cwd" | "model">,
  options?: { startedAt?: number; writeBoundary?: WriteBoundary; uiBadge?: string },
): Result {
  const startedAt = options?.startedAt ?? Date.now();
  return {
    content: [{ type: "text", text: bounded(text, MAX_HANDOFF_BYTES) }],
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
      parentCwd: ctx.cwd,
      effectiveCwd: ctx.cwd,
      parentModel: ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined,
    },
    isError: true,
  };
}

class CancellationGuard {
  private cancelled: boolean;
  private session?: AgentSession;
  private abortPromise?: Promise<void>;
  private abortError?: unknown;
  private readonly onAbort: () => void;

  constructor(
    private readonly signal: AbortSignal | undefined,
    private readonly label: string,
    private readonly onStopping: () => void,
  ) {
    this.cancelled = signal?.aborted ?? false;
    this.onAbort = () => this.triggerAbort();
    this.signal?.addEventListener("abort", this.onAbort, { once: true });
  }

  get isCancelled(): boolean {
    return this.cancelled;
  }

  get shutdownError(): unknown {
    return this.abortError;
  }

  attach(session: AgentSession): void {
    this.session = session;
  }

  check(): void {
    if (this.cancelled) throw new Error(`${this.label} cancelled.`);
  }

  triggerAbort(): void {
    this.cancelled = true;
    this.onStopping();
    if (this.session) {
      this.abortPromise = this.session.abort().catch((error: unknown) => {
        this.abortError = error;
      });
    }
  }

  async waitForAbort(): Promise<void> {
    this.signal?.removeEventListener("abort", this.onAbort);
    if (this.session) {
      await this.session.abort().catch((error: unknown) => {
        this.abortError = error;
      });
      await this.abortPromise;
    }
  }
}

async function shutdownExtensions(session: AgentSession, timeoutMs: number): Promise<void> {
  const shutdown = session.extensionRunner?.emit({ type: "session_shutdown", reason: "quit" }).catch(() => {});
  if (!shutdown) return;
  let timer: ReturnType<typeof setTimeout> | undefined;
  await Promise.race([
    shutdown,
    new Promise<void>((resolve) => {
      timer = setTimeout(resolve, timeoutMs);
      timer.unref();
    }),
  ]);
  if (timer) clearTimeout(timer);
}

function extractValidatedHandoff(session: AgentSession): string {
  // Pi removes failed/length responses from model context; the persisted branch still holds them.
  const entry = session.sessionManager
    .getBranch()
    .findLast((item) => item.type === "message" && item.message.role === "assistant");
  const last = entry?.type === "message" ? entry.message : undefined;
  if (!last || last.role !== "assistant") {
    throw new Error("Child ended without an assistant handoff.");
  }
  if (last.stopReason !== "stop") {
    throw new Error(`Child ended with ${last.stopReason}: ${last.errorMessage ?? "handoff may be incomplete"}`);
  }
  const text = session.getLastAssistantText()?.trim() ?? "";
  if (!text) throw new Error("Child returned an empty handoff.");
  if (Buffer.byteLength(text, "utf8") > MAX_HANDOFF_BYTES) {
    throw new Error(
      `Child handoff exceeds ${MAX_HANDOFF_BYTES} bytes; it was saved but not returned in full. Read the child session for the complete result.`,
    );
  }
  return text;
}

export async function runChildSession(
  spec: ChildAgentSpec,
  request: RunRequest,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: RunnerContext,
): Promise<Result> {
  const startedAt = Date.now();
  const parentModel = ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined;
  const telemetry = new SessionTelemetry({
    startedAt,
    writeBoundary: spec.writeBoundary,
    uiBadge: spec.uiBadge,
    parentCwd: ctx.cwd,
    parentModel,
  });
  const cancellation = new CancellationGuard(signal, spec.label, () => telemetry.setActivity("Stopping child…"));

  const emitUpdate = () => onUpdate?.({ content: [], details: telemetry.snapshot() });
  const timer = setInterval(emitUpdate, UPDATE_INTERVAL_MS);
  timer.unref();

  let session: AgentSession | undefined;
  let sessionManager: SessionManager | undefined;
  let releaseWorktreeLock: (() => void) | undefined;
  let unsubscribe: (() => void) | undefined;
  let extensionsBound = false;
  let sameCwd = true;
  let childStarted = false;
  let finalStatus: "ok" | "error" | "cancelled" = "error";
  let text = "";
  let usage: Usage | undefined;

  try {
    cancellation.check();
    const prepared = await prepareChildSession(spec, request, ctx, signal, () => cancellation.check());
    releaseWorktreeLock = prepared.releaseWorktreeLock;
    sameCwd = prepared.sameCwd;
    session = prepared.session;
    sessionManager = prepared.sessionManager;
    cancellation.attach(session);

    telemetry.setEffectiveCwd(sameCwd ? ctx.cwd : prepared.targetCwd);
    telemetry.setRequestedThinking(prepared.requestedThinking);
    telemetry.setSessionMetadata({
      effectiveModel: prepared.effectiveModel,
      effectiveThinking: prepared.effectiveThinking,
    });
    cancellation.check();

    if (spec.bindExtensions) {
      extensionsBound = true;
      await session.bindExtensions({});
      cancellation.check();
    }

    session.setSessionName(`${spec.sessionNamePrefix}: ${prepared.description}`);
    unsubscribe = session.subscribe((event) => {
      telemetry.handleEvent(
        event,
        session!,
        sessionManager!,
        () => cancellation.isCancelled,
        () => cancellation.triggerAbort(),
      );
    });

    telemetry.setActivity("Waiting for model…");
    emitUpdate();
    childStarted = true;

    // prompt() awaits retries, compaction, and continuation, unlike a single agent_end event.
    await session.prompt(spec.promptText, { expandPromptTemplates: false });
    await session.waitForIdle();
    cancellation.check();

    text = extractValidatedHandoff(session);
    finalStatus = "ok";
  } catch (error) {
    finalStatus = cancellation.isCancelled ? "cancelled" : "error";
    const reason = bounded(error instanceof Error ? error.message : String(error), MAX_ERROR_BODY_BYTES);
    text = cancellation.isCancelled ? `${spec.label} cancelled.` : `${spec.label} failed: ${reason}`;
    if (spec.writeBoundary === "writable" && childStarted) {
      text += sameCwd
        ? "\nThe shared working directory may contain partial changes; no rollback was performed."
        : "\nThe target working directory may contain partial changes; no rollback was performed.";
    }
  } finally {
    try {
      clearInterval(timer);
      await cancellation.waitForAbort();
      if (session) {
        unsubscribe?.();
        usage = sessionUsage(session.sessionManager.getEntries());
        if (extensionsBound) {
          await shutdownExtensions(
            session,
            spec.extensionShutdownTimeoutMs ?? DEFAULT_EXTENSION_SHUTDOWN_TIMEOUT_MS,
          );
        }
        session.dispose();
      }
      telemetry.refreshSessionFile(sessionManager);
      if (cancellation.shutdownError) {
        finalStatus = "error";
        text += `\nChild shutdown failed: ${bounded(String(cancellation.shutdownError), 2_000)}`;
      }
      telemetry.finalize(finalStatus, usage);
    } finally {
      releaseWorktreeLock?.();
    }
  }

  if (finalStatus === "ok") {
    return {
      content: [{ type: "text", text }],
      details: telemetry.snapshot(),
      isError: false,
      ...(usage ? { usage } : {}),
    };
  }

  const tail = telemetry.sessionFile ? `\nChild session: ${telemetry.sessionFile}` : undefined;
  const boundedError = formatBoundedError(text, tail, MAX_HANDOFF_BYTES);
  return {
    content: [{ type: "text", text: boundedError }],
    details: telemetry.snapshot(),
    isError: true,
    ...(usage ? { usage } : {}),
  };
}
