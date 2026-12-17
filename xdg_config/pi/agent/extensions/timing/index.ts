/**
 * Show the model tool durations and elapsed time since user input and visible replies.
 *
 * Runs on the `context` event (which receives a cloned transcript right before provider serialization)
 * so TUI rendering, session persistence, and prompt-cache prefix stability stay unaffected.
 */

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { annotateToolDurations } from "./timing.ts";

export { annotateToolDurations, formatDurationMs, formatDurationTag } from "./timing.ts";

export default function timing(pi: ExtensionAPI) {
  pi.on("context", (event) => {
    const messages = annotateToolDurations(event.messages);
    return messages ? { messages } : undefined;
  });
}
