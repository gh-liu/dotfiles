---
description: Restate current task status, constraints, decisions, and open questions
argument-hint: "[task or topic]"
---

Restate the status of: ${@:-the current task in this session}

Strategy:
- Capture the latest effective state rather than a chronological recap.
- Separate confirmed facts and agreed decisions from unverified assumptions or proposals; surface missing or ambiguous items as open questions instead of inferring them.

Output:
- Desired outcome, acceptance criteria, and explicit non-goals.
- Hard constraints and existing contracts that must hold.
- Completed work, remaining work, and agreed decisions.
- Unresolved questions affecting scope or direction (omit if none).

Boundary: Summarize only; do not modify files or investigate beyond cited references.

Continuation: If the user requested a plan and the recap confirms an agreed direction, proceed to planning without asking for the same decision again.
