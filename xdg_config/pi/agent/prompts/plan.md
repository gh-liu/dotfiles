---
description: Plan the implementation of an agreed direction or spec without modifying code
argument-hint: "[goal, chosen option, or spec]"
---

Plan: ${@:-the latest agreed direction, option, or spec in the current session}

Strategy:
- Ground the plan in the latest effective requirement, hard constraints, and non-goals in the current session; if no direction, option, or spec has been agreed on yet, refuse and stop instead of picking one.
- Inspect the relevant code, types, and contracts first so the plan is grounded in the codebase rather than assumptions.
- Define observable, implementation-independent acceptance criteria (conditions with measurable thresholds, invariants, or concrete failure cases) before detailing implementation steps; flag unsettled thresholds or failure semantics as open questions instead of guessing.
- Break the change into minimal, ordered, verifiable steps within the agreed scope, leaving no architectural, interface, or edge-case design decisions to the implementer.
- If existing code or contracts conflict with the direction, or a key design decision is still open, stop detailing the blocked part instead of guessing; explicitly flag any unverified external contracts that still need upfront evidence or a scheduled empirical check.

Output:
- Lead with scope, non-goals, observable acceptance criteria, and any blocking conflicts, open questions, or unverified external contracts; omit detailed steps for blocked parts.
- For unblocked parts, specify the exact target file boundary (create, modify, or delete), key type or interface signatures, ordered implementation steps, targeted verification or test cases mapped to those criteria, brief rejected alternatives (with reasons) when key trade-offs were settled, and any existing docs, ADRs, or contracts to record or update alongside the change.
- When the change crosses component boundaries, alters control or data flow, or introduces state transitions, include a minimal diagram showing the planned structure or flow and distinguishing planned elements from current behavior (omit for localized changes).

Boundary: Read-only; do not modify files or implement the plan.

Continuation: If the user requested both a plan and implementation, proceed with the agreed change once the plan has no blocking decisions or conflicts. Otherwise, stop at the plan.
