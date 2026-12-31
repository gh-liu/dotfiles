---
description: Align on the problem and current state; if a clear approach exists, re-examine its fit without editing
argument-hint: "[problem or approach]"
---

Reframe: ${@:-the current problem and approach in this session}

Strategy:
- Apply the latest relevant corrections and drop superseded proposals.
- If the problem itself is unclear, state what can be established, identify the gap, and stop.
- If no clear current approach exists yet, align on the problem and open decisions from the conversation alone without evaluating or proposing solutions.
- If a clear current approach exists, separate the underlying problem from the proposed fix and sunk cost, and lightly check key claims against relevant code, contracts, and evidence when available.

Output:
- Re-understand the problem: real goal vs. symptoms, scope, hard constraints, agreed acceptance criteria, and what is confirmed (facts, decisions, authorization) vs. assumed or open.
- Only when a clear current approach exists:
  - Restate the current approach and its key assumptions.
  - Re-examine the fit: whether it addresses the root problem, its weakest assumptions or failure modes, unnecessary complexity, and any simpler angle.
  - Close with whether to continue, adjust, or re-open exploration, plus any key ambiguity or missing evidence for the user to decide.
- When no clear approach exists, close only with the ambiguities that would change the work.

Boundary: Read-only. Verify lightly against relevant context only when evaluating an existing approach; do not plan implementation steps, make the decision for the user, or edit files.
