import type { Usage } from "@earendil-works/pi-ai";
import type { AgentSession, SessionManager } from "@earendil-works/pi-coding-agent";
import { bounded, formatBoundedError, MAX_ERROR_BODY_BYTES, MAX_HANDOFF_BYTES } from "./bounds.ts";
import { extractTurnHandoff, formatSessionIdNote } from "./handoff.ts";
import type { ChildAgentSpec, ExecutionBoundary, Result, Thinking } from "./types.ts";
import { SessionTelemetry, sessionUsage } from "../infrastructure/telemetry.ts";

const DEFAULT_EXTENSION_SHUTDOWN_TIMEOUT_MS = 5_000;
const UPDATE_INTERVAL_MS = 250;

const INTERRUPTED_WRITABLE_NOTICE =
  "[System note: This session was resumed after an earlier error or cancellation. Before continuing, inspect the workspace state (e.g. git status or relevant files) and do not assume interrupted tool calls completed.]\n\n";

export interface OpenedChildSessionInit {
  spec: ChildAgentSpec;
  boundary: ExecutionBoundary;
  description: string;
  sameCwd: boolean;
  effectiveModel: string;
  requestedThinking: Thinking;
  effectiveThinking: Thinking;
  session: AgentSession;
  sessionManager: SessionManager;
  resumed: boolean;
  turnNumber?: number;
  resumedFromStatus?: "ok" | "error" | "cancelled";
  interruptedPreviously: boolean;
  releaseLocks: () => void;
  parentCwd: string;
  parentModel?: string;
}

class CancellationGuard {
  private cancelled: boolean;
  private abortPromise?: Promise<void>;
  private abortError?: unknown;
  private readonly onAbort: () => void;

  constructor(
    private readonly signal: AbortSignal | undefined,
    private readonly label: string,
    private readonly session: AgentSession,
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

  check(): void {
    if (this.cancelled) throw new Error(`${this.label} cancelled.`);
  }

  triggerAbort(): void {
    this.cancelled = true;
    this.onStopping();
    if (typeof (this.session as { abortCompaction?: () => void }).abortCompaction === "function") {
      try {
        (this.session as { abortCompaction?: () => void }).abortCompaction?.();
      } catch {
        // Best effort alongside session.abort().
      }
    }
    this.abortPromise = this.session.abort().catch((error: unknown) => {
      this.abortError = error;
    });
  }

  async waitForAbort(): Promise<void> {
    this.signal?.removeEventListener("abort", this.onAbort);
    await this.session.abort().catch((error: unknown) => {
      this.abortError = error;
    });
    await this.abortPromise;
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

/**
 * Aggregate root representing a checked-out, locked child Pi session.
 * Owns its lock lease, executes one bounded turn with per-turn handoff/usage isolation,
 * and guarantees idempotent teardown + lock release via close().
 */
export class ChildSession {
  private closed = false;
  private running = false;
  private extensionsBound = false;

  constructor(private readonly init: OpenedChildSessionInit) {}

  get sessionId(): string {
    return this.init.sessionManager.getSessionId();
  }

  get boundary(): ExecutionBoundary {
    return this.init.boundary;
  }

  async runTurn(
    promptText: string,
    signal: AbortSignal | undefined,
    onUpdate: ((result: Result) => void) | undefined,
    startedAt: number,
  ): Promise<Result> {
    if (this.closed) throw new Error("Cannot run a turn on a closed ChildSession.");
    if (this.running) throw new Error("ChildSession cannot execute concurrent turns.");
    this.running = true;

    const { spec, boundary, session, sessionManager, resumed, interruptedPreviously, sameCwd } = this.init;
    const priorEntries = sessionManager.getEntries();
    const beforeEntryCount = priorEntries.length;
    const priorEntryIds = new Set(priorEntries.map((entry) => entry.id));

    const telemetry = new SessionTelemetry({
      startedAt,
      writeBoundary: spec.writeBoundary,
      uiBadge: spec.uiBadge,
      parentCwd: this.init.parentCwd,
      parentModel: this.init.parentModel,
      resumed,
      turnNumber: this.init.turnNumber,
      resumedFromStatus: this.init.resumedFromStatus,
      usageStartIndex: beforeEntryCount,
    });
    telemetry.setEffectiveCwd(sameCwd ? this.init.parentCwd : boundary.cwd);
    telemetry.setRequestedThinking(this.init.requestedThinking);
    telemetry.setSessionMetadata({
      effectiveModel: this.init.effectiveModel,
      effectiveThinking: this.init.effectiveThinking,
    });

    const cancellation = new CancellationGuard(signal, spec.label, session, () =>
      telemetry.setActivity("Stopping child…"),
    );

    const emitUpdate = () => onUpdate?.({ content: [], details: telemetry.snapshot() });
    const timer = setInterval(emitUpdate, UPDATE_INTERVAL_MS);
    timer.unref();

    let unsubscribe: (() => void) | undefined;
    let childStarted = false;
    let finalStatus: "ok" | "error" | "cancelled" = "error";
    let text = "";
    let usage: Usage | undefined;

    try {
      cancellation.check();
      if (spec.bindExtensions) {
        this.extensionsBound = true;
        await session.bindExtensions({});
        cancellation.check();
      }

      if (!resumed) {
        session.setSessionName(`${spec.sessionNamePrefix}: ${this.init.description}`);
      }

      unsubscribe = session.subscribe((event) => {
        telemetry.handleEvent(
          event,
          session,
          sessionManager,
          () => cancellation.isCancelled,
          () => cancellation.triggerAbort(),
        );
      });

      telemetry.setActivity("Waiting for model…");
      emitUpdate();
      cancellation.check();
      childStarted = true;

      const effectivePrompt =
        resumed && interruptedPreviously && spec.writeBoundary === "writable"
          ? `${INTERRUPTED_WRITABLE_NOTICE}${promptText}`
          : promptText;

      // prompt() awaits retries, compaction, and continuation, unlike a single agent_end event.
      await session.prompt(effectivePrompt, { expandPromptTemplates: false });
      await session.waitForIdle();
      cancellation.check();

      text = extractTurnHandoff(session, priorEntryIds);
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
      clearInterval(timer);
      await cancellation.waitForAbort();
      unsubscribe?.();
      const entries = sessionManager.getEntries();
      usage = sessionUsage(entries, beforeEntryCount);
      const cumulativeUsage = resumed ? sessionUsage(entries, 0) : undefined;
      telemetry.refreshSessionFile(sessionManager, spec.resumable === true);
      if (cancellation.shutdownError) {
        finalStatus = "error";
        text += `\nChild shutdown failed: ${bounded(String(cancellation.shutdownError), 2_000)}`;
      }
      telemetry.finalize(finalStatus, usage, cumulativeUsage);
      this.running = false;
    }

    const resumableId = spec.resumable ? telemetry.sessionId : undefined;
    if (finalStatus === "ok") {
      const content: { type: "text"; text: string }[] = [{ type: "text", text }];
      if (resumableId) {
        content.push({ type: "text", text: formatSessionIdNote(resumableId) });
      }
      return {
        content,
        details: telemetry.snapshot(),
        isError: false,
        ...(usage ? { usage } : {}),
      };
    }

    const tail = telemetry.sessionFile ? `\nChild session: ${telemetry.sessionFile}` : undefined;
    const boundedError = formatBoundedError(text, tail, MAX_HANDOFF_BYTES);
    const errorContent: { type: "text"; text: string }[] = [{ type: "text", text: boundedError }];
    if (resumableId) {
      errorContent.push({ type: "text", text: formatSessionIdNote(resumableId) });
    }
    return {
      content: errorContent,
      details: telemetry.snapshot(),
      isError: true,
      ...(usage ? { usage } : {}),
    };
  }

  async close(): Promise<void> {
    if (this.closed) return;
    this.closed = true;
    try {
      if (this.extensionsBound) {
        await shutdownExtensions(
          this.init.session,
          this.init.spec.extensionShutdownTimeoutMs ?? DEFAULT_EXTENSION_SHUTDOWN_TIMEOUT_MS,
        );
      }
      this.init.session.dispose();
    } finally {
      this.init.releaseLocks();
    }
  }
}
