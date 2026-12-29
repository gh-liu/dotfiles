---
description: Explore distinct candidate solutions and compare trade-offs without recommending or modifying code
argument-hint: "[problem or requirement]"
---

Explore candidate solutions for: ${@:-the latest problem or requirement in the current session}

Strategy:
- If no concrete problem or requirement is clear, ask for one and stop.
- Reconcile current constraints and non-goals with relevant code, contracts, and evidence, and explore genuinely distinct viable options including a minimal baseline.

Output:
- Lead with hard constraints, then compare viable options side by side on trade-offs, failure conditions, and feasibility gaps.

Boundary: Read-only. Leave the choice to the user; do not recommend, choose, or implement a solution.
