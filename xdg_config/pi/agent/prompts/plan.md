---
description: Plan the implementation of an agreed solution without modifying code
argument-hint: "[agreed solution]"
---

Plan: ${@:-the latest agreed solution in the current session}

Strategy:
- If no solution has been agreed, identify the missing decision and stop.
- Inspect relevant code, contracts, and checks to turn the agreed solution into observable acceptance cases and dependency-ordered steps; keep local fixes proportional.

Output:
- Lead with scope, non-goals, acceptance criteria, and material gaps, then map cases to affected files, checks, and ordered steps.

Boundary: Read-only for this step; do not decide open trade-offs, modify files, or implement the plan.
