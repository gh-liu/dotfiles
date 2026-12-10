---
description: Isolate the root cause of a bug or failure without modifying code
argument-hint: "[bug, error, or target]"
---

Diagnose: ${@:-the latest bug, failing check, or unexpected behavior in the current session}

Strategy:
- Anchor the diagnosis in the latest observed symptom or failure; if none is provided or present in the session, ask for one and stop instead of guessing.
- Use the smallest read-only check that distinguishes the remaining explanations.

Output:
- Lead with the cause and the evidence that distinguishes it from the alternatives.
- If the evidence is inconclusive, report what remains possible and the next check that would separate those possibilities.

Boundary: Read-only for this step; do not modify files or implement a fix.

Continuation: If the evidence establishes the cause and the user has authorized the fix, apply it. If materially different fixes remain, report the choice instead of making it.
