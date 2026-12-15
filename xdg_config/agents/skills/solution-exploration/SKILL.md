---
name: solution-exploration
description: Develop and compare viable solutions to a defined engineering problem. Use when generating alternatives or weighing trade-offs, risks, and assumptions, not when clarifying the problem or documenting a settled decision.
metadata:
  kind: strategy
---

# Solution exploration

Develop distinct solutions from verified constraints and compare them against the same requirements. For local, reversible changes, compare alternatives when asked. Confirm before choosing an option that changes scope or guarantees, or is costly to reverse.

## Derive hard constraints

- Inspect affected code, interfaces, schemas, tests, and active architectural documentation to identify invariants that must hold.
- Separate fixed constraints—such as external protocols, compatibility guarantees, operational limits, and explicit non-goals—from local conventions that a change can safely revise.

## Shape distinct options

- Include the smallest viable change that satisfies the constraints as a baseline whenever one exists.
- For each additional layer (cache, queue, proxy, adapter), identify the requirement or risk the baseline cannot address and a check that would demonstrate the benefit.
- Make additional candidates differ in mechanism, boundary placement, or trade-off rather than phrasing.
- Drop options that violate hard constraints. If none remain, surface the conflict rather than silently relaxing a constraint.
- If only one option remains, explain why and skip the comparison instead of inventing alternatives.
- Apply the end-to-end argument when placing boundaries: enforce correctness guarantees at endpoints holding the full context, and treat lower-layer checks or caches strictly as performance optimizations rather than substitutes for end-to-end verification.
- Challenge apparent binary compromises before accepting them as inevitable: test whether decoupling, extraction, pre-computation, buffering, or control inversion can eliminate the underlying contradiction, and explicitly declare the secondary operational cost of any such transform (skip transforms when the design is already balanced).

## Compare trade-offs and risks

- Evaluate all viable options against the same acceptance criteria and concrete domain scenarios rather than generic "best practices" judged out of context. Follow existing project patterns and prioritize correctness and security first, then maintainability, then performance unless requirements state otherwise.
- Analyze what each option couples together—both static dependencies (shared schemas, libraries, deployment units) and dynamic coupling (synchronous vs. asynchronous communication, atomic vs. eventual consistency, orchestration vs. choreography)—along with failure behavior, partial rollout, reversibility, and operational burden.
- Surface the unverified assumptions each option depends on—distinguishing siloed external contracts that require upfront evidence from acknowledged risks deferred to an empirical check.
- Recommend an option only when asked. Name the condition or measurement that would change the recommendation. Otherwise, present trade-offs neutrally.

## Examples

**Webhook deduplication.** Require at most one job per `delivery_id` over 24 hours across races, retries, cache eviction, and worker crashes. Drop Redis-only checks or TTL locks that violate this guarantee. Compare viable options: Option A atomically inserts the job (or outbox row) via Postgres `INSERT ... ON CONFLICT (delivery_id) DO NOTHING` with 24-hour retention (minimal baseline); Option B adds a post-commit Redis lookup ahead of Postgres to shed duplicate retry storms.

**Conflicting hard constraints.** When a service requires both zero-downtime schema migration and synchronous strict foreign-key validation on a 200M-row table, report the lock-duration conflict instead of silently dropping a constraint, and present phased backfill trade-offs for the user to decide.

References: Neal Ford, Mark Richards, Pramod Sadalage, and Zhamak Dehghani, *Software Architecture: The Hard Parts*; J. H. Saltzer, D. P. Reed, and D. D. Clark, *End-to-End Arguments in System Design* (ACM TOCS 1984).
