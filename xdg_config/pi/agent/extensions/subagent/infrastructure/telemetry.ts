import { existsSync } from "node:fs";
import type { Usage } from "@earendil-works/pi-ai";
import type { AgentSession, AgentSessionEvent, SessionEntry, SessionManager } from "@earendil-works/pi-coding-agent";
import type {
  Details,
  RunStatus,
  Thinking,
  ThinkingEntry,
  TimelineEntry,
  ToolCallEntry,
  WriteBoundary,
} from "../domain/types.ts";
import {
  appendBoundedUtf8,
  extractToolError,
  MAX_ENTRIES,
  MAX_THINKING_BYTES,
  serializeToolArgs,
} from "../domain/bounds.ts";

/**
 * Match Pi's session statistics: aggregate persisted entries starting from `startIndex`
 * rather than streaming events or active context, avoiding dropped retries or double-counted compactions
 * and ensuring resumed turns report only incremental usage.
 */
export function sessionUsage(entries: SessionEntry[], startIndex = 0): Usage | undefined {
  let total: Usage | undefined;
  for (let i = Math.max(0, startIndex); i < entries.length; i++) {
    const entry = entries[i];
    const usage = entry.type === "message"
      && (entry.message.role === "assistant" || entry.message.role === "toolResult")
      ? entry.message.usage
      : entry.type === "usage" || entry.type === "compaction" || entry.type === "branch_summary"
        ? entry.usage
        : undefined;
    if (!usage) continue;
    if (!total) {
      total = { ...usage, cost: { ...usage.cost } };
      continue;
    }
    for (const key of ["input", "output", "cacheRead", "cacheWrite", "totalTokens"] as const) {
      total[key] += usage[key];
    }
    for (const key of ["cacheWrite1h", "reasoning"] as const) {
      if (usage[key] !== undefined) total[key] = (total[key] ?? 0) + usage[key];
    }
    for (const key of ["input", "output", "cacheRead", "cacheWrite", "total"] as const) {
      total.cost[key] += usage.cost[key];
    }
  }
  return total;
}

export interface TelemetryInit {
  startedAt: number;
  writeBoundary: WriteBoundary;
  uiBadge?: string;
  parentCwd: string;
  parentModel?: string;
  resumed?: boolean;
  turnNumber?: number;
  resumedFromStatus?: "ok" | "error" | "cancelled";
  usageStartIndex?: number;
}

interface ThinkingRun {
  startedAt: number;
  entry?: ThinkingEntry;
  openIndices: Set<number>;
  lastContentIndex?: number;
}

/**
 * Owns all live child-session telemetry state: timeline entries, thinking segments,
 * nested tool tracking, bounded eviction, and immutable snapshot generation.
 */
export class SessionTelemetry {
  private readonly details: Details;
  private readonly activeToolIds = new Set<string>();
  private readonly thoughtsByIndex = new Map<number, ThinkingRun>();
  private currentThinkingRun?: ThinkingRun;
  private currentMessageThoughts: ThinkingEntry[] = [];
  private readonly evictedParentIds = new Set<string>();
  private readonly usageStartIndex: number;
  private thoughtCounter = 0;

  constructor(init: TelemetryInit) {
    this.usageStartIndex = init.usageStartIndex ?? 0;
    this.details = {
      status: "running",
      startedAt: init.startedAt,
      activity: "Starting child…",
      entries: [],
      omitted: 0,
      running: 0,
      writeBoundary: init.writeBoundary,
      ...(init.uiBadge ? { uiBadge: init.uiBadge } : {}),
      ...(init.resumed ? { resumed: true } : {}),
      ...(init.turnNumber !== undefined ? { turnNumber: init.turnNumber } : {}),
      ...(init.resumedFromStatus ? { resumedFromStatus: init.resumedFromStatus } : {}),
      parentCwd: init.parentCwd,
      effectiveCwd: init.parentCwd,
      ...(init.parentModel ? { parentModel: init.parentModel } : {}),
    };
  }

  get status(): RunStatus {
    return this.details.status;
  }

  get sessionFile(): string | undefined {
    return this.details.sessionFile;
  }

  get sessionId(): string | undefined {
    return this.details.sessionId;
  }

  setActivity(activity: string): void {
    this.details.activity = activity;
  }

  setEffectiveCwd(cwd: string): void {
    this.details.effectiveCwd = cwd;
  }

  setRequestedThinking(thinking: Thinking): void {
    this.details.requestedThinking = thinking;
  }

  setSessionMetadata(meta: { effectiveModel: string; effectiveThinking: Thinking }): void {
    this.details.effectiveModel = meta.effectiveModel;
    this.details.effectiveThinking = meta.effectiveThinking;
  }

  refreshSessionFile(manager: SessionManager | undefined, trackResumableId = false): void {
    const sessionFile = manager?.getSessionFile();
    if (sessionFile && existsSync(sessionFile)) {
      this.details.sessionFile = sessionFile;
      if (trackResumableId && manager) {
        const hasMessage = manager.getEntries().some((entry) => entry.type === "message");
        if (hasMessage) {
          this.details.sessionId = manager.getSessionId();
        }
      }
    }
  }

  handleEvent(
    event: AgentSessionEvent,
    session: AgentSession,
    manager: SessionManager,
    isCancelled: () => boolean,
    onLateStartWhileCancelled: () => void,
  ): void {
    if ((event.type === "agent_start" || event.type === "compaction_start") && isCancelled()) {
      onLateStartWhileCancelled();
    }
    this.refreshSessionFile(manager);

    switch (event.type) {
      case "message_start":
        if (event.message.role === "assistant" && !isCancelled()) {
          this.resetMessageThoughts();
        }
        break;
      case "message_update":
        if (!isCancelled()) this.handleMessageUpdate(event);
        break;
      case "message_end":
        if (event.message.role === "assistant" && !isCancelled()) {
          this.closeOpenThoughts(
            ["stop", "toolUse"].includes(event.message.stopReason) ? "ok" : "error",
          );
          const reasoning = event.message.usage?.reasoning;
          if (
            typeof reasoning === "number"
            && Number.isFinite(reasoning)
            && reasoning > 0
            && this.currentMessageThoughts.length === 1
          ) {
            this.currentMessageThoughts[0].tokens = reasoning;
          }
          this.resetMessageThoughts();
        }
        break;
      case "tool_execution_start":
        this.handleToolStart(event, session, isCancelled());
        break;
      case "tool_execution_end":
        this.handleToolEnd(event, isCancelled());
        break;
      case "turn_end":
        this.details.usage = sessionUsage(session.sessionManager.getEntries(), this.usageStartIndex);
        break;
      case "auto_retry_start":
        if (!isCancelled()) {
          this.details.activity = `Retrying (${event.attempt}/${event.maxAttempts})…`;
          this.details.usage = sessionUsage(session.sessionManager.getEntries(), this.usageStartIndex);
        }
        break;
      case "auto_retry_end":
        if (!isCancelled()) this.details.activity = "Waiting for model…";
        break;
      case "compaction_start":
        if (!isCancelled()) this.details.activity = "Compacting child context…";
        break;
      case "compaction_end":
        if (!isCancelled()) {
          this.details.activity = "Waiting for model…";
          this.details.usage = sessionUsage(session.sessionManager.getEntries(), this.usageStartIndex);
        }
        break;
    }
  }

  finalize(status: Exclude<RunStatus, "running">, usage?: Usage, cumulativeUsage?: Usage): void {
    if (usage) this.details.usage = usage;
    if (cumulativeUsage && cumulativeUsage.totalTokens > (usage?.totalTokens ?? 0)) {
      this.details.cumulativeUsage = cumulativeUsage;
    }
    this.details.status = status;
    this.details.durationMs = Date.now() - this.details.startedAt;
    this.details.activity = status === "ok" ? "Complete" : status === "cancelled" ? "Cancelled" : "Failed";
    this.details.running = 0;

    for (const entry of this.details.entries) {
      if (entry.status === "running") {
        entry.status = status === "cancelled" ? "cancelled" : "error";
        entry.durationMs = Date.now() - entry.startedAt;
      }
    }
  }

  snapshot(): Details {
    return {
      ...this.details,
      entries: this.details.entries.map((entry) => ({ ...entry })),
      ...(this.details.usage
        ? { usage: { ...this.details.usage, cost: { ...this.details.usage.cost } } }
        : {}),
      ...(this.details.cumulativeUsage
        ? { cumulativeUsage: { ...this.details.cumulativeUsage, cost: { ...this.details.cumulativeUsage.cost } } }
        : {}),
    };
  }

  private resetMessageThoughts(): void {
    this.thoughtsByIndex.clear();
    this.currentThinkingRun = undefined;
    this.currentMessageThoughts = [];
  }

  private getOrCreateThinkingRun(contentIndex: number): ThinkingRun {
    let run = this.thoughtsByIndex.get(contentIndex) ?? this.currentThinkingRun;
    if (!run) {
      run = { startedAt: Date.now(), openIndices: new Set() };
      this.currentThinkingRun = run;
    }
    run.openIndices.add(contentIndex);
    this.thoughtsByIndex.set(contentIndex, run);
    return run;
  }

  private handleMessageUpdate(event: Extract<AgentSessionEvent, { type: "message_update" }>): void {
    const delta = event.assistantMessageEvent;
    if (delta.type === "thinking_start") {
      const run = this.getOrCreateThinkingRun(delta.contentIndex);
      if (run.entry && run.entry.status !== "running") {
        run.entry.status = "running";
        delete run.entry.durationMs;
      }
    } else if (delta.type === "thinking_delta" && delta.delta) {
      const run = this.getOrCreateThinkingRun(delta.contentIndex);
      if (!run.entry) {
        run.entry = {
          kind: "thinking",
          id: `thinking-${++this.thoughtCounter}`,
          text: "",
          status: "running",
          startedAt: run.startedAt,
        };
        this.pushEntry(run.entry);
        this.currentMessageThoughts.push(run.entry);
        run.lastContentIndex = delta.contentIndex;
      } else if (run.entry.status !== "running") {
        run.entry.status = "running";
        delete run.entry.durationMs;
      }

      let chunk = delta.delta;
      if (run.lastContentIndex !== undefined && run.lastContentIndex !== delta.contentIndex) {
        run.lastContentIndex = delta.contentIndex;
        if (run.entry.text.length > 0) {
          const sep = run.entry.text.endsWith("\n\n") ? "" : run.entry.text.endsWith("\n") ? "\n" : "\n\n";
          chunk = `${sep}${chunk}`;
        }
      }

      if (!run.entry.truncated) {
        const next = appendBoundedUtf8(run.entry.text, chunk, MAX_THINKING_BYTES);
        run.entry.text = next.text;
        if (next.truncated) run.entry.truncated = true;
      }
    } else if (delta.type === "thinking_end") {
      const run = this.thoughtsByIndex.get(delta.contentIndex);
      this.thoughtsByIndex.delete(delta.contentIndex);
      if (run) {
        run.openIndices.delete(delta.contentIndex);
        if (run.entry && run.openIndices.size === 0) {
          run.entry.status = "ok";
          run.entry.durationMs = Date.now() - run.entry.startedAt;
        }
      }
    } else if (delta.type.startsWith("text") || delta.type.startsWith("toolcall")) {
      this.currentThinkingRun = undefined;
    }

    if (this.activeToolIds.size === 0) {
      if (delta.type.startsWith("thinking")) {
        this.details.activity = delta.type === "thinking_end" ? "Waiting for model…" : "Thinking";
      } else if (delta.type.startsWith("text")) {
        this.details.activity = "Writing…";
      } else if (delta.type.startsWith("toolcall")) {
        this.details.activity = "Preparing tool call…";
      }
    }
  }

  private closeOpenThoughts(status: "ok" | "error"): void {
    for (const { entry } of this.thoughtsByIndex.values()) {
      if (entry?.status === "running") {
        entry.status = status;
        entry.durationMs = Date.now() - entry.startedAt;
      }
    }
  }

  private handleToolStart(
    event: Extract<AgentSessionEvent, { type: "tool_execution_start" }>,
    session: AgentSession,
    cancelled: boolean,
  ): void {
    this.activeToolIds.add(event.toolCallId);
    this.details.running = this.activeToolIds.size;
    this.details.toolCount = (this.details.toolCount ?? 0) + 1;

    const { argsJson, truncated, codeLines } = serializeToolArgs(event.args);
    const parentId = "parentToolCallId" in event && typeof event.parentToolCallId === "string"
      ? event.parentToolCallId
      : undefined;
    const parentEvicted = parentId !== undefined && this.evictedParentIds.has(parentId);

    const entry: ToolCallEntry = {
      kind: "tool",
      id: event.toolCallId,
      ...(parentId ? { parentId } : {}),
      ...(parentEvicted ? { parentEvicted: true } : {}),
      name: event.toolName,
      argsJson,
      ...(truncated ? { argsTruncated: true } : {}),
      ...(codeLines !== undefined ? { codeLines } : {}),
      status: "running",
      startedAt: Date.now(),
    };
    this.pushEntry(entry);

    if (!cancelled) {
      this.details.activity = `Running ${this.activeToolIds.size} tool${this.activeToolIds.size === 1 ? "" : "s"}…`;
    }
    if (!parentId) {
      this.details.usage = sessionUsage(session.sessionManager.getEntries(), this.usageStartIndex);
    }
  }

  private handleToolEnd(
    event: Extract<AgentSessionEvent, { type: "tool_execution_end" }>,
    cancelled: boolean,
  ): void {
    this.activeToolIds.delete(event.toolCallId);
    this.details.running = this.activeToolIds.size;

    const entry = this.details.entries.find(
      (item): item is ToolCallEntry => item.kind === "tool" && item.id === event.toolCallId,
    );
    if (entry) {
      entry.status = cancelled ? "cancelled" : event.isError ? "error" : "ok";
      const sdkDuration = "durationMs" in event && typeof (event as { durationMs?: unknown }).durationMs === "number"
        ? (event as { durationMs: number }).durationMs
        : undefined;
      entry.durationMs = sdkDuration ?? Date.now() - entry.startedAt;
      if (event.isError && !cancelled) {
        const errorSummary = extractToolError(event.result);
        if (errorSummary) entry.errorSummary = errorSummary;
      }
    }

    if (!cancelled) {
      this.details.activity = this.activeToolIds.size > 0
        ? `Running ${this.activeToolIds.size} tool${this.activeToolIds.size === 1 ? "" : "s"}…`
        : "Waiting for model…";
    }
  }

  private pushEntry(entry: TimelineEntry): void {
    if (this.details.entries.length >= MAX_ENTRIES) {
      const dropIndex = this.details.entries.findIndex((item) => item.status !== "running");
      const [evicted] = this.details.entries.splice(dropIndex >= 0 ? dropIndex : 0, 1);
      if (evicted?.kind === "tool") this.evictedParentIds.add(evicted.id);
      this.details.omitted += 1;
    }
    this.details.entries.push(entry);
  }
}
