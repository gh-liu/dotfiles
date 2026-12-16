/**
 * Pi extension entrypoint for the live status footer and thinking-colored editor borders.
 *
 * Activity state transitions live in ./activity.ts, session usage/context snapshots in
 * ./snapshot.ts, formatting and palette helpers in ./format.ts, and TUI rendering in
 * ./footer.ts and ./editor-border.ts.
 */

import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import {
  createActivityState,
  hasSpinner,
  reduceActivity,
  resolveActivity,
  SPINNER_CYCLE,
  type ActivityEvent,
  type ActivityState,
} from "./activity.ts";
import { createStatusEditorFactory } from "./editor-border.ts";
import { renderStatusLine } from "./footer.ts";
import { createSnapshotStore } from "./snapshot.ts";

export { formatDirectory } from "./format.ts";

const SPINNER_INTERVAL_MS = 80;

interface SpinnerClock {
  readonly frame: number;
  start(onTick: () => void): void;
  stop(): void;
}

function createSpinnerClock(): SpinnerClock {
  let frame = 0;
  let timer: ReturnType<typeof setInterval> | undefined;

  return {
    get frame() {
      return frame;
    },
    start(onTick: () => void) {
      if (timer !== undefined) return;
      timer = setInterval(() => {
        frame = (frame + 1) % SPINNER_CYCLE;
        onTick();
      }, SPINNER_INTERVAL_MS);
    },
    stop() {
      if (timer !== undefined) clearInterval(timer);
      timer = undefined;
      frame = 0;
    },
  };
}

export default function status(pi: ExtensionAPI) {
  let activityState: ActivityState = createActivityState(true);
  let currentSessionManager: ExtensionContext["sessionManager"] | undefined;
  let renderFooter: (() => void) | undefined;
  const snapshotStore = createSnapshotStore();
  const spinner = createSpinnerClock();

  const isCurrentSession = (ctx: ExtensionContext) => ctx.sessionManager === currentSessionManager;
  const isActiveTui = (ctx: ExtensionContext) => ctx.mode === "tui" && isCurrentSession(ctx);

  const syncActivity = () => {
    if (renderFooter !== undefined && hasSpinner(resolveActivity(activityState))) {
      spinner.start(() => renderFooter?.());
    } else {
      spinner.stop();
    }
    renderFooter?.();
  };

  const dispatch = (event: ActivityEvent, forceRender = false) => {
    const next = reduceActivity(activityState, event);
    if (next === activityState && !forceRender) return;
    activityState = next;
    syncActivity();
  };

  const refresh = (ctx: ExtensionContext) => {
    snapshotStore.refresh(pi, ctx);
    renderFooter?.();
  };

  pi.on("session_start", (_event, ctx) => {
    spinner.stop();
    if (ctx.mode !== "tui") {
      activityState = createActivityState(true);
      currentSessionManager = undefined;
      snapshotStore.clear();
      renderFooter = undefined;
      return;
    }

    currentSessionManager = ctx.sessionManager;
    activityState = reduceActivity(activityState, { type: "session_start", idle: ctx.isIdle() });
    snapshotStore.refresh(pi, ctx);

    ctx.ui.setWorkingVisible(false);
    ctx.ui.setEditorComponent?.(
      createStatusEditorFactory({
        getTheme: () => ctx.ui.theme,
        getSnapshot: () => snapshotStore.peek(),
      }),
    );

    const cwd = ctx.cwd;
    ctx.ui.setFooter((tui, theme, footerData) => {
      let disposed = false;
      const triggerRender = () => {
        if (!disposed && isCurrentSession(ctx)) tui.requestRender();
      };
      renderFooter = triggerRender;
      const unsubscribe = footerData.onBranchChange(triggerRender);
      if (hasSpinner(resolveActivity(activityState))) {
        spinner.start(() => renderFooter?.());
      }
      return {
        render(width: number) {
          return [
            renderStatusLine({
              theme,
              width,
              activity: resolveActivity(activityState),
              spinnerFrame: spinner.frame,
              snapshot: snapshotStore.resolve(pi, ctx),
              branch: footerData.getGitBranch(),
              cwd,
            }),
          ];
        },
        invalidate() { },
        dispose() {
          if (disposed) return;
          disposed = true;
          unsubscribe();
          if (renderFooter === triggerRender) {
            renderFooter = undefined;
            if (isCurrentSession(ctx)) spinner.stop();
          }
        },
      };
    });
  });

  pi.on("before_agent_start", (_event, ctx) => {
    if (isActiveTui(ctx)) dispatch({ type: "before_agent_start" });
  });

  pi.on("agent_start", (_event, ctx) => {
    if (isActiveTui(ctx)) dispatch({ type: "agent_start" });
  });

  pi.on("ui_prompt_start", (_event, ctx) => {
    if (isActiveTui(ctx)) dispatch({ type: "ui_prompt_start" });
  });

  pi.on("ui_prompt_end", (_event, ctx) => {
    if (isActiveTui(ctx)) dispatch({ type: "ui_prompt_end" });
  });

  pi.on("message_update", (event, ctx) => {
    if (!isActiveTui(ctx)) return;
    const messageEvent = event.assistantMessageEvent;
    dispatch({
      type: "message_update",
      eventType: messageEvent.type,
      reason: "reason" in messageEvent ? messageEvent.reason : undefined,
    });
  });

  pi.on("message_end", (event, ctx) => {
    if (!isActiveTui(ctx)) return;
    dispatch({
      type: "message_end",
      role: event.message.role,
      stopReason: "stopReason" in event.message ? event.message.stopReason : undefined,
    });
  });

  pi.on("tool_execution_start", (event, ctx) => {
    if (!isActiveTui(ctx) || event.parentToolCallId !== undefined) return;
    dispatch({ type: "tool_execution_start", toolCallId: event.toolCallId });
  });

  pi.on("tool_execution_update", (event, ctx) => {
    if (!isActiveTui(ctx) || event.parentToolCallId !== undefined) return;
    dispatch({ type: "tool_execution_update", toolCallId: event.toolCallId });
  });

  pi.on("tool_execution_end", (event, ctx) => {
    if (!isActiveTui(ctx) || event.parentToolCallId !== undefined) return;
    dispatch({ type: "tool_execution_end", toolCallId: event.toolCallId });
  });

  pi.on("agent_settled", (_event, ctx) => {
    if (!isActiveTui(ctx)) return;
    snapshotStore.refresh(pi, ctx);
    dispatch({ type: "agent_settled", idle: ctx.isIdle() }, true);
  });

  pi.on("turn_end", (_event, ctx) => {
    if (isActiveTui(ctx)) refresh(ctx);
  });
  pi.on("model_select", (_event, ctx) => {
    if (isActiveTui(ctx)) refresh(ctx);
  });
  pi.on("thinking_level_select", (_event, ctx) => {
    if (isActiveTui(ctx)) refresh(ctx);
  });
  pi.on("session_info_changed", (_event, ctx) => {
    if (isActiveTui(ctx)) refresh(ctx);
  });

  pi.on("session_tree", (_event, ctx) => {
    if (!isActiveTui(ctx)) return;
    snapshotStore.refresh(pi, ctx);
    dispatch({ type: "session_tree", idle: ctx.isIdle() }, true);
  });

  pi.on("session_before_compact", (_event, ctx) => {
    if (isActiveTui(ctx)) dispatch({ type: "session_before_compact" });
  });

  pi.on("session_compact", (event, ctx) => {
    if (!isActiveTui(ctx)) return;
    snapshotStore.refresh(pi, ctx);
    dispatch(
      {
        type: "session_compact",
        reason: event.reason,
        willRetry: event.willRetry,
        idle: ctx.isIdle(),
      },
      true,
    );
  });

  pi.on("session_compact_failed", (event, ctx) => {
    if (!isActiveTui(ctx)) return;
    snapshotStore.refresh(pi, ctx);
    dispatch(
      {
        type: "session_compact_failed",
        reason: event.reason,
        willRetry: event.willRetry,
        aborted: event.aborted,
        idle: ctx.isIdle(),
      },
      true,
    );
  });

  pi.on("session_shutdown", (_event, ctx) => {
    if (!isCurrentSession(ctx)) return;
    ctx.ui.setFooter(undefined);
    ctx.ui.setEditorComponent?.(undefined);
    ctx.ui.setWorkingVisible?.(true);
    spinner.stop();
    activityState = createActivityState(true);
    currentSessionManager = undefined;
    snapshotStore.clear();
    renderFooter = undefined;
  });
}
