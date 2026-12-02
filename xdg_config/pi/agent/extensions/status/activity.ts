/**
 * Pure state machine and display metadata for footer activity status.
 *
 * Pi event                                                  Footer activity
 * --------------------------------------------------------  ----------------
 * session_start (idle), agent_settled (idle, unless ERROR)  READY
 * session_start (active), before_agent_start, agent_start   WAITING
 * content phase end or assistant message_end (non-error)    WAITING
 * thinking_start, thinking_delta                            THINKING
 * text_start, text_delta                                    STREAMING
 * toolcall_start, toolcall_delta                            TOOL CALLING
 * tool_execution_start, tool_execution_update               RUNNING TOOLS
 * last tool_execution_end                                   WAITING
 * session_before_compact                                    COMPACTING
 * ui_prompt_start (overlay over base activity)              INPUT NEEDED
 * assistant provider error / compaction failure             ERROR
 *
 * WAITING is the conservative fallback while the agent is active but Pi exposes no
 * current thinking, text streaming, or tool execution activity.
 */

import type { NordColor } from "./format.ts";

export type Activity =
  | "ready"
  | "waiting"
  | "thinking"
  | "streaming"
  | "tool_calling"
  | "running_tools"
  | "compacting"
  | "awaiting_user"
  | "error";

export type BaseActivity = Exclude<Activity, "awaiting_user">;

const ACTIVE_SPINNER_FRAMES = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"] as const;
const THINKING_FRAMES = ["∼", "≈", "≋", "≈"] as const;
const TOOL_SPINNER_FRAMES = ["›", "»", "≫", "»"] as const;

// LCM of 10 (active) and 4 (thinking/tool) so every spinner cycles without skipping frames.
export const SPINNER_CYCLE = 20;

export interface ActivityDisplay {
  readonly color: NordColor;
  readonly label: string;
  readonly spinner: readonly string[];
}

export const ACTIVITY_DISPLAY = {
  ready: { color: "blue", label: "● READY", spinner: [] },
  waiting: { color: "amber", label: "WAITING", spinner: ACTIVE_SPINNER_FRAMES },
  thinking: { color: "purple", label: "THINKING", spinner: THINKING_FRAMES },
  streaming: { color: "amber", label: "STREAMING", spinner: ACTIVE_SPINNER_FRAMES },
  tool_calling: { color: "cyan", label: "TOOL CALLING", spinner: TOOL_SPINNER_FRAMES },
  running_tools: { color: "cyan", label: "RUNNING TOOLS", spinner: TOOL_SPINNER_FRAMES },
  compacting: { color: "purple", label: "COMPACTING", spinner: THINKING_FRAMES },
  awaiting_user: { color: "green", label: "◇ INPUT NEEDED", spinner: [] },
  error: { color: "red", label: "◌ ERROR", spinner: [] },
} as const satisfies Record<Activity, ActivityDisplay>;

export interface ActivityState {
  readonly base: BaseActivity;
  readonly uiPromptActive: boolean;
  readonly agentRunActive: boolean;
  readonly compacting: boolean;
  readonly executingToolCalls: ReadonlySet<string>;
}

export type ActivityEvent =
  | { type: "session_start"; idle: boolean }
  | { type: "before_agent_start" }
  | { type: "agent_start" }
  | { type: "ui_prompt_start" }
  | { type: "ui_prompt_end" }
  | { type: "message_update"; eventType: string; reason?: string }
  | { type: "message_end"; role: string; stopReason?: string }
  | { type: "tool_execution_start"; toolCallId: string }
  | { type: "tool_execution_update"; toolCallId: string }
  | { type: "tool_execution_end"; toolCallId: string }
  | { type: "agent_settled"; idle: boolean }
  | { type: "session_tree"; idle: boolean }
  | { type: "session_before_compact" }
  | { type: "session_compact"; reason?: string; willRetry?: boolean; idle: boolean }
  | { type: "session_compact_failed"; reason?: string; willRetry?: boolean; aborted?: boolean; idle: boolean };

const EMPTY_TOOL_CALLS: ReadonlySet<string> = new Set();

export function createActivityState(idle = true): ActivityState {
  return {
    base: idle ? "ready" : "waiting",
    uiPromptActive: false,
    agentRunActive: !idle,
    compacting: false,
    executingToolCalls: EMPTY_TOOL_CALLS,
  };
}

export function resolveActivity(state: ActivityState): Activity {
  return state.uiPromptActive ? "awaiting_user" : state.base;
}

export function hasSpinner(activity: Activity): boolean {
  return ACTIVITY_DISPLAY[activity].spinner.length > 0;
}

export function formatActivityLabel(activity: Activity, spinnerFrame: number): string {
  const display = ACTIVITY_DISPLAY[activity];
  if (display.spinner.length === 0) return display.label;
  const frame = ((spinnerFrame % display.spinner.length) + display.spinner.length) % display.spinner.length;
  return `${display.spinner[frame]} ${display.label}`;
}

function activityAfterCompaction(
  agentRunActive: boolean,
  event: { reason?: string; willRetry?: boolean; idle: boolean },
): BaseActivity {
  if (event.willRetry) return "waiting";
  if (event.reason === "manual") return "ready";
  return agentRunActive || !event.idle ? "waiting" : "ready";
}

function addToolCall(calls: ReadonlySet<string>, id: string): ReadonlySet<string> {
  if (calls.has(id)) return calls;
  const next = new Set(calls);
  next.add(id);
  return next;
}

function removeToolCall(calls: ReadonlySet<string>, id: string): ReadonlySet<string> {
  if (!calls.has(id)) return calls;
  const next = new Set(calls);
  next.delete(id);
  return next.size === 0 ? EMPTY_TOOL_CALLS : next;
}

export function reduceActivity(state: ActivityState, event: ActivityEvent): ActivityState {
  switch (event.type) {
    case "session_start":
      return createActivityState(event.idle);

    case "before_agent_start":
    case "agent_start":
      return {
        ...state,
        base: "waiting",
        agentRunActive: true,
        compacting: false,
        executingToolCalls: EMPTY_TOOL_CALLS,
      };

    case "ui_prompt_start":
      return state.uiPromptActive ? state : { ...state, uiPromptActive: true };

    case "ui_prompt_end":
      return state.uiPromptActive ? { ...state, uiPromptActive: false } : state;

    case "message_update": {
      let nextBase: BaseActivity | undefined;
      switch (event.eventType) {
        case "start":
        case "thinking_end":
        case "text_end":
        case "toolcall_end":
        case "done":
          nextBase = "waiting";
          break;
        case "thinking_start":
        case "thinking_delta":
          nextBase = "thinking";
          break;
        case "text_start":
        case "text_delta":
          nextBase = "streaming";
          break;
        case "toolcall_start":
        case "toolcall_delta":
          nextBase = "tool_calling";
          break;
        case "error":
          nextBase = event.reason === "error" ? "error" : "waiting";
          break;
      }
      return nextBase === undefined ? state : { ...state, base: nextBase };
    }

    case "message_end":
      if (event.role !== "assistant") return state;
      return {
        ...state,
        base:
          event.stopReason === "error"
            ? "error"
            : state.executingToolCalls.size > 0
              ? "running_tools"
              : "waiting",
      };

    case "tool_execution_start":
    case "tool_execution_update":
      return {
        ...state,
        base: "running_tools",
        executingToolCalls: addToolCall(state.executingToolCalls, event.toolCallId),
      };

    case "tool_execution_end": {
      const executingToolCalls = removeToolCall(state.executingToolCalls, event.toolCallId);
      return {
        ...state,
        base: executingToolCalls.size > 0 ? "running_tools" : "waiting",
        executingToolCalls,
      };
    }

    case "agent_settled":
      return {
        ...state,
        agentRunActive: false,
        executingToolCalls: EMPTY_TOOL_CALLS,
        base: event.idle && state.base !== "error" ? "ready" : state.base,
      };

    case "session_tree":
      return state.base === "error" && event.idle ? { ...state, base: "ready" } : state;

    case "session_before_compact":
      return {
        ...state,
        base: "compacting",
        compacting: true,
      };

    case "session_compact":
      return {
        ...state,
        compacting: false,
        base: activityAfterCompaction(state.agentRunActive, event),
      };

    case "session_compact_failed": {
      const wasCompacting = state.compacting;
      if (event.aborted) {
        return {
          ...state,
          compacting: false,
          base: activityAfterCompaction(state.agentRunActive, event),
        };
      }
      if (wasCompacting) {
        return {
          ...state,
          compacting: false,
          base: "error",
        };
      }
      return state.compacting ? { ...state, compacting: false } : state;
    }
  }
}
