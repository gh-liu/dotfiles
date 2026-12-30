import type { AgentSession, SessionEntry } from "@earendil-works/pi-coding-agent";
import { MAX_HANDOFF_BYTES } from "./bounds.ts";

export const SESSION_ID_NOTE_PREFIX = "[subagent_session: ";

export function formatSessionIdNote(sessionId: string): string {
  return `${SESSION_ID_NOTE_PREFIX}${sessionId}]`;
}

export function isSessionIdNote(text: string): boolean {
  return /^\[subagent_session: [^\]\s]+\]$/.test(text.trim());
}

function extractAssistantText(content: unknown): string {
  if (typeof content === "string") return content.trim();
  if (!Array.isArray(content)) return "";
  return content
    .filter((block): block is { type: "text"; text: string } =>
      Boolean(block) && typeof block === "object" && (block as { type?: unknown }).type === "text" && typeof (block as { text?: unknown }).text === "string",
    )
    .map((block) => block.text)
    .join("")
    .trim();
}

/**
 * Validate and extract the handoff produced during the current turn only.
 * Entries that existed before the turn (identified by `priorEntryIds`) are ignored so a
 * resumed session can never return an earlier turn's reply as a fresh success.
 */
export function extractTurnHandoff(session: AgentSession, priorEntryIds: ReadonlySet<string>): string {
  const branch = session.sessionManager.getBranch();
  let lastAssistant: Extract<SessionEntry, { type: "message" }> | undefined;
  for (let i = branch.length - 1; i >= 0; i--) {
    const entry = branch[i];
    if (priorEntryIds.has(entry.id)) continue;
    if (entry.type === "message" && entry.message.role === "assistant") {
      lastAssistant = entry;
      break;
    }
  }
  const last = lastAssistant?.message;
  if (!last || last.role !== "assistant") {
    throw new Error("Child ended without an assistant handoff.");
  }
  if (last.stopReason !== "stop") {
    throw new Error(`Child ended with ${last.stopReason}: ${last.errorMessage ?? "handoff may be incomplete"}`);
  }
  const text = extractAssistantText(last.content);
  if (!text) throw new Error("Child returned an empty handoff.");
  if (Buffer.byteLength(text, "utf8") > MAX_HANDOFF_BYTES) {
    throw new Error(
      `Child handoff exceeds ${MAX_HANDOFF_BYTES} bytes; it was saved but not returned in full. Read the child session for the complete result.`,
    );
  }
  return text;
}
