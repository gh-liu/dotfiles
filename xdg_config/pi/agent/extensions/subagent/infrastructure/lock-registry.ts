interface ActiveSessionLock {
  sessionId: string;
  description: string;
}

const activeSessionLocks = new Map<string, ActiveSessionLock>();

/**
 * In-process mutual exclusion for a single persisted child session ID.
 * Prevents concurrent writes to the same JSONL transcript (even for read-only sessions).
 */
export function acquireSessionLock(sessionId: string, description: string): () => void {
  const existing = activeSessionLocks.get(sessionId);
  if (existing) {
    throw new Error(
      `Subagent session "${sessionId}" is already running ("${existing.description}"). Concurrent resume of the same session is not allowed.`,
    );
  }
  activeSessionLocks.set(sessionId, { sessionId, description });
  let released = false;
  return () => {
    if (released) return;
    released = true;
    activeSessionLocks.delete(sessionId);
  };
}
