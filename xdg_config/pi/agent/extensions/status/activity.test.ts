import { describe, expect, test } from "vitest";
import {
  createActivityState,
  formatActivityLabel,
  hasSpinner,
  reduceActivity,
  resolveActivity,
  SPINNER_CYCLE,
  type ActivityEvent,
  type ActivityState,
} from "./activity.ts";

function apply(initial: ActivityState, events: ActivityEvent[]): ActivityState {
  return events.reduce(reduceActivity, initial);
}

describe("activity state machine", () => {
  test("initializes from idle state and transitions on agent start events", () => {
    expect(resolveActivity(createActivityState(true))).toBe("ready");
    expect(resolveActivity(createActivityState(false))).toBe("waiting");

    let state = createActivityState(true);
    state = reduceActivity(state, { type: "before_agent_start" });
    expect(resolveActivity(state)).toBe("waiting");
    expect(state.agentRunActive).toBe(true);

    state = apply(createActivityState(true), [
      { type: "agent_start" },
      { type: "message_update", eventType: "thinking_start" },
    ]);
    expect(resolveActivity(state)).toBe("thinking");
  });

  test("tracks streaming, tool calling, concurrent tool execution, and non-assistant message_end", () => {
    let state = createActivityState(false);

    state = reduceActivity(state, { type: "message_update", eventType: "text_delta" });
    expect(resolveActivity(state)).toBe("streaming");

    state = reduceActivity(state, { type: "message_update", eventType: "text_end" });
    expect(resolveActivity(state)).toBe("waiting");

    state = reduceActivity(state, { type: "message_update", eventType: "toolcall_start" });
    expect(resolveActivity(state)).toBe("tool_calling");

    state = reduceActivity(state, { type: "tool_execution_start", toolCallId: "t1" });
    state = reduceActivity(state, { type: "tool_execution_start", toolCallId: "t2" });
    expect(resolveActivity(state)).toBe("running_tools");

    // Non-assistant messages do not alter activity; assistant message_end keeps running_tools while active.
    expect(reduceActivity(state, { type: "message_end", role: "toolResult" })).toBe(state);
    state = reduceActivity(state, { type: "message_end", role: "assistant", stopReason: "toolUse" });
    expect(resolveActivity(state)).toBe("running_tools");

    state = reduceActivity(state, { type: "tool_execution_end", toolCallId: "t1" });
    expect(resolveActivity(state)).toBe("running_tools");

    state = reduceActivity(state, { type: "tool_execution_end", toolCallId: "t2" });
    expect(resolveActivity(state)).toBe("waiting");
  });

  test("overlays ui_prompt over base activity without clearing ERROR, COMPACTING, or RUNNING TOOLS", () => {
    // Running tools preserved across prompt.
    let state = apply(createActivityState(false), [
      { type: "tool_execution_start", toolCallId: "tool-1" },
      { type: "ui_prompt_start" },
    ]);
    expect(resolveActivity(state)).toBe("awaiting_user");
    state = reduceActivity(state, { type: "ui_prompt_end" });
    expect(resolveActivity(state)).toBe("running_tools");

    // Background updates while prompt is visible still update base activity underneath.
    state = apply(createActivityState(true), [
      { type: "ui_prompt_start" },
      { type: "message_update", eventType: "thinking_delta" },
    ]);
    expect(resolveActivity(state)).toBe("awaiting_user");
    state = reduceActivity(state, { type: "ui_prompt_end" });
    expect(resolveActivity(state)).toBe("thinking");

    // Compaction preserved across prompt.
    state = apply(createActivityState(true), [
      { type: "session_before_compact" },
      { type: "ui_prompt_start" },
    ]);
    expect(resolveActivity(state)).toBe("awaiting_user");
    state = reduceActivity(state, { type: "ui_prompt_end" });
    expect(resolveActivity(state)).toBe("compacting");

    // Error + settle while prompt is open surfaces ERROR on prompt close.
    state = apply(createActivityState(true), [
      { type: "before_agent_start" },
      { type: "ui_prompt_start" },
      { type: "message_end", role: "assistant", stopReason: "error" },
      { type: "agent_settled", idle: true },
    ]);
    expect(resolveActivity(state)).toBe("awaiting_user");
    state = reduceActivity(state, { type: "ui_prompt_end" });
    expect(resolveActivity(state)).toBe("error");
  });

  test("retains ERROR across agent_settled until a new run starts or idle session_tree navigation", () => {
    let state = apply(createActivityState(false), [
      { type: "agent_start" },
      { type: "message_update", eventType: "error", reason: "error" },
      { type: "message_end", role: "assistant", stopReason: "error" },
      { type: "agent_settled", idle: true },
    ]);
    expect(resolveActivity(state)).toBe("error");

    // Busy session_tree keeps ERROR; idle session_tree clears ERROR.
    expect(resolveActivity(reduceActivity(state, { type: "session_tree", idle: false }))).toBe("error");
    expect(resolveActivity(reduceActivity(state, { type: "session_tree", idle: true }))).toBe("ready");

    // Starting a new run clears ERROR into WAITING.
    state = reduceActivity(state, { type: "agent_start" });
    expect(resolveActivity(state)).toBe("waiting");
  });

  test("handles manual, auto, aborted, retry, and precondition compaction lifecycle", () => {
    // Precondition failure before session_before_compact does not enter ERROR.
    let state = createActivityState(true);
    state = reduceActivity(state, {
      type: "session_compact_failed",
      reason: "manual",
      aborted: false,
      willRetry: false,
      idle: true,
    });
    expect(resolveActivity(state)).toBe("ready");

    // Real failure after session_before_compact enters ERROR.
    state = apply(createActivityState(true), [
      { type: "session_before_compact" },
      { type: "session_compact_failed", aborted: false, idle: true },
    ]);
    expect(resolveActivity(state)).toBe("error");

    // Manual compaction returns to READY even when idle is still false.
    state = apply(createActivityState(true), [
      { type: "session_before_compact" },
      { type: "session_compact", reason: "manual", willRetry: false, idle: false },
    ]);
    expect(resolveActivity(state)).toBe("ready");

    // Auto compaction stays WAITING while agent run is active until agent_settled.
    state = apply(createActivityState(false), [
      { type: "agent_start" },
      { type: "session_before_compact" },
      { type: "session_compact", reason: "threshold", willRetry: false, idle: false },
    ]);
    expect(resolveActivity(state)).toBe("waiting");
    state = reduceActivity(state, { type: "agent_settled", idle: true });
    expect(resolveActivity(state)).toBe("ready");

    // Aborted compaction follows post-compaction fallback; willRetry forces WAITING.
    state = apply(createActivityState(true), [
      { type: "session_before_compact" },
      { type: "session_compact_failed", aborted: true, willRetry: true, idle: true },
    ]);
    expect(resolveActivity(state)).toBe("waiting");
  });

  test("exposes spinner presence and cycles 4-frame and 10-frame spinners cleanly across SPINNER_CYCLE", () => {
    expect(hasSpinner("ready")).toBe(false);
    expect(hasSpinner("awaiting_user")).toBe(false);
    expect(hasSpinner("error")).toBe(false);
    expect(hasSpinner("thinking")).toBe(true);
    expect(hasSpinner("waiting")).toBe(true);
    expect(hasSpinner("running_tools")).toBe(true);

    const thinkingFrames = Array.from({ length: SPINNER_CYCLE + 4 }, (_, index) =>
      formatActivityLabel("thinking", index % SPINNER_CYCLE),
    );
    expect(thinkingFrames.slice(18, 24)).toEqual([
      "≋ THINKING",
      "≈ THINKING",
      "∼ THINKING",
      "≈ THINKING",
      "≋ THINKING",
      "≈ THINKING",
    ]);
    expect(formatActivityLabel("ready", 5)).toBe("● READY");
  });
});
