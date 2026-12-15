---
name: solution-exploration
description: Compare viable engineering solutions to a defined problem. Use when identifying hard constraints, generating distinct alternatives to the smallest viable change, or assessing each option’s trade-offs, risks, costs, and assumptions.
metadata:
  kind: strategy
---

# Solution exploration

Compare viable engineering solutions for a defined problem. Start with a minimal baseline and make each alternative justify its added costs. For a small reversible change, skip comparison unless the user requests it.

## Establish the design constraints

- Inspect affected code, interfaces, schemas, tests, and active architectural decisions to find invariants that every option must preserve.
- Separate fixed constraints such as external protocols, compatibility guarantees, operational limits, and explicit non-goals from conventions the design may change.

## Generate distinct options

- Start with the smallest change that meets every constraint. Make alternatives differ in mechanism, boundary placement, or trade-off rather than wording.
- For each additional layer, such as a proxy, queue, or cache, name a requirement or risk the baseline cannot address and a check that would demonstrate the benefit.
- Keep end-to-end guarantees at the endpoints with the information to enforce them. A lower-layer check can improve performance without replacing the final correctness check.
- Challenge apparent either/or choices. Could moving a boundary, buffering work, precomputing a result, or inverting control remove the conflict? Include the new operational cost. Skip this search if both goals are already met.

## Compare trade-offs, risks, and assumptions

- Exclude options that violate a hard constraint. If none survive, explain the conflict instead of relaxing a constraint. If only one survives, explain why rather than inventing another.
- Compare the same scenarios and acceptance criteria across all viable solutions. Respect existing project patterns. Unless requirements say otherwise, prioritize correctness and security, then maintainability, then performance.
- Identify what each design couples structurally (shared schemas, libraries, deployment units) and at runtime (synchronous calls, coordination, consistency). Compare failure behavior, partial rollout, reversibility, and operational burden.
- For each option, distinguish external contracts that must be verified before adoption from assumptions that can be tested later.
- Present trade-offs neutrally unless the user requests a recommendation. When recommending an option, explain what evidence would change it.
- Leave choices that change scope or guarantees, or are expensive to reverse, to the user.

## Examples

**Webhook deduplication.** Require at most one job per `delivery_id` over 24 hours across races, retries, cache eviction, and worker crashes. Drop Redis-only checks or TTL locks that violate this guarantee. Compare viable options: Option A atomically inserts the job (or outbox row) via Postgres `INSERT ... ON CONFLICT (delivery_id) DO NOTHING` with 24-hour retention (minimal baseline); Option B adds a post-commit Redis lookup ahead of Postgres to shed duplicate retry storms.

**Conflicting hard constraints.** When a service requires both zero-downtime schema migration and synchronous strict foreign-key validation on a 200M-row table, report the lock-duration conflict instead of silently dropping a constraint, and present phased backfill trade-offs for the user to decide.

References: Neal Ford, Mark Richards, Pramod Sadalage, and Zhamak Dehghani, *Software Architecture: The Hard Parts*; J. H. Saltzer, D. P. Reed, and D. D. Clark, *End-to-End Arguments in System Design* (ACM TOCS 1984).
