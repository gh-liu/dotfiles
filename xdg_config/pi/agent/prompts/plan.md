---
description: Plan the implementation of an agreed solution without modifying code
argument-hint: "[agreed solution]"
---

Plan: ${@:-the latest agreed solution in the current session}

Strategy:
- Ground the plan in the latest effective requirement, hard constraints, and non-goals in the current session. If no solution has been agreed on yet, stop instead of choosing one.
- Inspect the relevant code, types, contracts, and existing tests. Define observable, implementation-independent acceptance criteria.
- Derive test cases from the criteria. Use them to check the design against the required invariants.
- Focus on decisions that affect correctness, scope, contracts, or costly trade-offs. Leave reversible implementation details open. If a conflict or missing decision blocks part of the plan, identify the dependency and continue with independent steps.

Output:
- Lead with scope, non-goals, acceptance criteria, and any blocking conflicts, open questions, or unverified external contracts.
- Map acceptance criteria to existing checks and missing test cases, then give the smallest ordered steps, affected files, and how to verify each step.
- Scale detail to the change. For a local fix, the affected behavior, edit location, and regression check may suffice. Include interface signatures, settled trade-offs, or documentation updates when they constrain implementation.
- Include a minimal diagram when it clarifies a change across components, flows, or states.

Boundary: Read-only for this step; do not modify files or implement the plan.
