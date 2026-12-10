---
description: Plan the implementation of an agreed direction or spec without modifying code
argument-hint: "[goal, chosen option, or spec]"
---

Plan: ${@:-the latest agreed direction, option, or spec in the current session}

Strategy:
- Ground the plan in the latest effective requirement, hard constraints, and non-goals in the current session; if no direction, option, or spec has been agreed on yet, refuse and stop instead of picking one.
- Inspect the relevant code, types, and contracts first, then define observable, implementation-independent acceptance criteria before breaking work into minimal, ordered, verifiable steps.
- Leave no architectural, interface, or edge-case design decisions to the implementer; if existing code conflicts with the direction or a key decision or threshold is still open, stop detailing the blocked part instead of guessing.

Output:
- Lead with scope, non-goals, acceptance criteria, and any blocking conflicts, open questions, or unverified external contracts.
- For unblocked parts, specify the target file boundary (create, modify, or delete), key type or interface signatures, ordered steps, targeted verification mapped to the criteria, settled trade-offs with rejected alternatives, and any docs, ADRs, or contracts to update.
- Include a minimal diagram when the change crosses component boundaries or alters flow or state (omit for localized changes).

Boundary: Read-only for this step; do not modify files or implement the plan.

Continuation: If the user requested both a plan and implementation, proceed with the agreed change once the plan has no blocking decisions or conflicts. Otherwise, stop at the plan.
