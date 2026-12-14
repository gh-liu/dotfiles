---
description: Plan the implementation of an agreed direction or spec without modifying code
argument-hint: "[goal, chosen option, or spec]"
---

Plan: ${@:-the latest agreed direction, option, or spec in the current session}

Strategy:
- Ground the plan in the latest effective requirement, hard constraints, and non-goals in the current session; if no direction, option, or spec has been agreed on yet, refuse and stop instead of picking one.
- Inspect the relevant code, types, contracts, and existing tests. Define observable, implementation-independent acceptance criteria.
- Derive concrete test cases from the criteria before designing the implementation. Use them to constrain the design and explain why it satisfies the criteria and preserves the required invariants.
- Leave no architectural, interface, or edge-case design decisions to the implementer; if existing code conflicts with the direction or a key decision or threshold is still open, stop detailing the blocked part instead of guessing.

Output:
- Lead with scope, non-goals, acceptance criteria, and any blocking conflicts, open questions, or unverified external contracts.
- Before the implementation steps, present the test cases mapped to acceptance criteria and identify existing coverage and gaps.
- For unblocked parts, specify the target file boundary (create, modify, or delete), key type or interface signatures, minimal ordered steps, how to verify each step against the criteria, settled trade-offs with rejected alternatives, and any docs, ADRs, or contracts to update.
- Include a minimal diagram when the change crosses component boundaries or alters flow or state (omit for localized changes).

Boundary: Read-only for this step; do not modify files or implement the plan.
