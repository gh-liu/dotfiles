---
description: Explore distinct candidate solutions and compare trade-offs without recommending or modifying code
argument-hint: "[problem or requirement]"
---

Explore candidate solutions for: ${@:-the latest problem or requirement in the current session}

Strategy:
- If there is no concrete problem or requirement, ask for one and stop.
- Identify the decision to be made. Reconcile current constraints and non-goals with the code, contracts and relevant external evidence.
- Separate independent choices from mutually exclusive alternatives. Show compatible combinations only when their interaction changes feasibility or trade-offs.
- Include the smallest change that works, or keeping the current behavior or deferring it when either still works. Preserve every hard constraint. Test the assumption most likely to eliminate an option against available read-only evidence. Keep unverified candidates distinct from feasible ones.

Output:
- Lead with constraints. Compare viable options side by side against the same criteria. Explain the mechanism behind each material trade-off, likely failure conditions and unverified assumptions.
- If only one option fits, say why. If none is confirmed, distinguish conflicting constraints from missing evidence and identify what would settle feasibility.
- Include a minimal diagram when component boundaries or control or data flow differ. Omit it for local or purely parametric differences.

Boundary: Read-only. Leave the choice to the user; do not recommend a solution, modify files, or implement it.
