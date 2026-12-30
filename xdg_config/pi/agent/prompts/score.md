---
description: Assess supplied options without edits and recommend only when the evidence supports a stable choice
argument-hint: "[candidate options]"
---

Score and compare: ${@:-the candidate options under discussion for the latest requirement or problem in the current session}

Strategy:
- If no candidate options were supplied, ask for them and stop.
- Evaluate supplied options against current requirements and hard constraints to determine whether the evidence supports a stable choice.

Output:
- Report eligibility and supporting evidence. Include scores and sensitivity where justified, then give any stable recommendation or explain what prevents it.

Boundary: Read-only. Assess only supplied options, recommend only a stable unique leader, and leave the final decision to the user.
