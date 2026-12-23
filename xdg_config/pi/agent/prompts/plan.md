---
description: Plan the implementation of an agreed solution without modifying code
argument-hint: "[agreed solution]"
---

Plan: ${@:-the latest agreed solution in the current session}

Strategy:
- Start from the agreed solution, current requirement, hard constraints and non-goals. If no solution has been agreed, identify the missing decision and stop.
- Inspect relevant code, types, contracts and tests. Express acceptance criteria as observable outcomes independent of implementation. Label proposed criteria and leave unspecified thresholds open.
- For each material rule, derive a concrete case with starting conditions, action and expected outcome. Add a boundary or failure case when it could reveal a broken invariant. Use these cases to challenge the design.
- Surface decisions affecting correctness, scope, contracts or costly trade-offs. Leave reversible details open. If a conflict or missing decision blocks one step, identify the dependency and continue planning independent work.

Output:
- Lead with scope, non-goals, acceptance criteria and material gaps, including unverified external contracts.
- Map each criterion to existing checks and missing cases. Order the smallest steps by dependency. Name affected files, the observable result for each step and any failed check that would invalidate later steps.
- For a local fix, the behavior, edit location and regression check may suffice. Include signatures, settled trade-offs or documentation changes when they constrain implementation. Add a small diagram only when it clarifies component interactions, flows or states.

Boundary: Read-only for this step; do not modify files or implement the plan.
