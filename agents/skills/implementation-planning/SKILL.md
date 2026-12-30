---
name: implementation-planning
description: Plan how to implement an agreed solution. Use when mapping acceptance criteria to concrete cases, affected files, existing and missing checks, and dependency-ordered steps. Skip choosing between candidate designs.
metadata:
  kind: strategy
  uses: problem-definition, code-reading
---

# Implementation planning

Turn an agreed solution into a dependency-ordered implementation plan anchored to observable checks. Use this when the design choice is settled and the remaining question is how to deliver and verify it. For a local fix with clear behavior, naming the expected behavior, edit location, and regression check may suffice.

## Establish the implementation boundary

- Start from the agreed solution, current requirement, hard constraints, non-goals, and agreed observable acceptance criteria. If no solution has been agreed, identify the missing decision and stop.
- Inspect relevant code, types, contracts, and existing tests so the plan matches real callers and seams.
- Flag unverified external contracts and separate settled design decisions from reversible implementation details.

## Map acceptance criteria to cases

- Carry forward agreed observable acceptance criteria rather than redefining the problem; only when upstream criteria are missing, draft minimal observable pass conditions, label them as proposed, and leave unspecified business thresholds open.
- For each material rule, derive a concrete case with starting conditions, action, expected outcome, and forbidden side effects.
- Add boundary, retry, concurrency, or failure cases when they could expose a broken invariant, and use those cases to challenge the plan before implementation.

## Locate existing and missing checks

- Map each acceptance criterion to existing checks and verify what those checks actually assert rather than trusting their names.
- Identify missing cases, coverage gaps, and any check whose failure would invalidate assumptions required by later steps.

## Order changes by dependency

- Order the smallest coherent steps by dependency so each step leaves the system in a verifiable state.
- For each step, name affected files, the observable result, and how to verify it.
- Include interface signatures, compatibility or migration stages, rollback dependencies, or documentation updates when they constrain implementation.

## Isolate unresolved decisions

- Surface open decisions that affect correctness, scope, external contracts, or costly trade-offs, while leaving reversible local details open.
- When a conflict or missing decision blocks one step, name the dependency and continue planning independent steps.

## Examples

**Payment retry plan.** When the requirement states a duplicate request must charge at most once, include a concrete case where the first charge succeeds, the response is lost, and the client retries with the same idempotency key; assert at most one charge, and keep the final order state (e.g., paid vs. refunded) open until confirmed. If the required HTTP status on retry is still undecided, isolate that step as blocked and continue planning the idempotency store and reconciliation checks.

References: Gojko Adzic, *Specification by Example*; Martin Fowler, *Given When Then*; Cucumber, *Example Mapping*; NASA Systems Engineering Handbook, *Appendix D: Requirements Verification Matrix*.
