import type { ToolExecutionEndEvent, ToolExecutionStartEvent, ToolExecutionUpdateEvent } from "@earendil-works/pi-coding-agent";
import type { Details, RunStatus } from "../../domain/types.ts";
import { singleLine, summarizeTask } from "./format.ts";

export function resolveWidgetEnabled(settings: unknown): { enabled: boolean; warning?: string } {
  const section = (settings as Record<string, unknown> | undefined)?.subagent;
  if (section === undefined) return { enabled: true };
  if (!section || typeof section !== "object" || Array.isArray(section)) {
    return { enabled: true, warning: "Invalid subagent setting: expected an object. Widget defaults to on." };
  }
  const widget = (section as Record<string, unknown>).widget;
  if (widget === undefined) return { enabled: true };
  if (typeof widget === "boolean") return { enabled: widget };
  return { enabled: true, warning: "Invalid subagent.widget setting: expected a boolean. Widget defaults to on." };
}

function readDetails(value: unknown): Details | undefined {
  if (!value || typeof value !== "object") return undefined;
  const details = value as Partial<Details>;
  return typeof details.startedAt === "number" && Number.isFinite(details.startedAt)
    && typeof details.activity === "string" && Array.isArray(details.entries)
    ? details as Details
    : undefined;
}

export interface WidgetRun {
  toolName: "subagent" | "oracle" | "scout";
  title: string;
  cwd: string;
  readOnly: boolean;
  resumed?: boolean;
  sessionId?: string;
  turnNumber?: number;
  blind?: boolean;
  modelOverride?: string;
  status: RunStatus;
  startedAt: number;
  durationMs?: number;
  details?: Details;
  error?: string;
}

export class SubagentWidgetStore {
  private readonly batch = new Map<string, WidgetRun>();

  get runs(): readonly WidgetRun[] {
    return [...this.batch.values()];
  }

  get active(): boolean {
    return this.batch.size > 0;
  }

  get hasThinking(): boolean {
    for (const run of this.batch.values()) {
      if (run.status !== "running") continue;
      if (run.details?.activity === "Thinking") return true;
      if (run.details?.entries.some((entry) => entry.kind === "thinking" && entry.status === "running")) return true;
    }
    return false;
  }

  start(event: ToolExecutionStartEvent, cwd: string, now = Date.now()): boolean {
    const { toolCallId, toolName, parentToolCallId } = event;
    const isDelegate = toolName === "subagent";
    if (parentToolCallId !== undefined || (!isDelegate && toolName !== "oracle" && toolName !== "scout") || this.batch.has(toolCallId)) return false;
    const args = event.args as {
      task?: unknown;
      description?: unknown;
      readOnly?: unknown;
      resume?: unknown;
      includeParentSession?: unknown;
      model?: unknown;
    } | undefined;
    const title = toolName === "oracle" && typeof args?.task === "string" ? summarizeTask(args.task, Infinity) : args?.description;
    this.batch.set(toolCallId, {
      toolName,
      title: typeof title === "string" ? singleLine(title) : "",
      cwd,
      readOnly: toolName === "scout" || (isDelegate && args?.readOnly === true),
      ...(isDelegate && typeof args?.resume === "string" && args.resume.trim()
        ? { resumed: true, sessionId: args.resume.trim() }
        : {}),
      blind: toolName === "oracle" && (args?.includeParentSession === undefined || args?.includeParentSession === false),
      modelOverride: isDelegate && typeof args?.model === "string" ? args.model.trim() : undefined,
      status: "running",
      startedAt: now,
    });
    return true;
  }

  update(event: ToolExecutionUpdateEvent): boolean {
    const run = this.getRunning(event);
    const details = readDetails(event.partialResult?.details);
    if (!run || !details) return false;
    this.applyDetails(run, details);
    return true;
  }

  end(event: ToolExecutionEndEvent, now = Date.now()): boolean {
    const run = this.getRunning(event);
    if (!run) return false;
    const details = readDetails(event.result?.details);
    if (details) this.applyDetails(run, details);
    run.status = details?.status === "cancelled" ? "cancelled" : event.isError || details?.status === "error" ? "error" : "ok";
    run.durationMs = details?.durationMs ?? event.durationMs ?? now - run.startedAt;
    if (run.status === "error" && Array.isArray(event.result?.content)) {
      const block = event.result.content.find((item: { type?: string } | null) => item?.type === "text");
      if (typeof block?.text === "string") run.error = singleLine(block.text.split("\n", 1)[0]);
    }
    return true;
  }

  clear(): void {
    this.batch.clear();
  }

  private getRunning(event: ToolExecutionUpdateEvent | ToolExecutionEndEvent): WidgetRun | undefined {
    const run = this.batch.get(event.toolCallId);
    return event.parentToolCallId === undefined && run?.toolName === event.toolName && run.status === "running" ? run : undefined;
  }

  private applyDetails(run: WidgetRun, details: Details): void {
    run.details = details;
    run.startedAt = details.startedAt;
    run.readOnly = details.writeBoundary === "strict-readonly" || details.uiBadge === "Read-only" || run.readOnly;
    if (details.resumed) run.resumed = true;
    if (details.sessionId) run.sessionId = details.sessionId;
    if (details.turnNumber !== undefined) run.turnNumber = details.turnNumber;
    if (run.toolName === "oracle") {
      run.blind = details.uiBadge === "Blind";
    }
  }
}

const priority: Record<RunStatus, number> = { running: 0, error: 1, cancelled: 2, ok: 3 };

export function selectVisibleRuns(runs: readonly WidgetRun[], maxVisible = 5) {
  const selected = new Set([...runs].sort((a, b) => priority[a.status] - priority[b.status]).slice(0, maxVisible));
  const visible: WidgetRun[] = [];
  let hiddenRunning = 0;
  let hiddenDone = 0;
  let hiddenFailed = 0;
  for (const run of runs) {
    if (selected.has(run)) visible.push(run);
    else if (run.status === "running") hiddenRunning++;
    else if (run.status === "error") hiddenFailed++;
    else hiddenDone++;
  }
  return { visible, hiddenRunning, hiddenDone, hiddenFailed };
}
