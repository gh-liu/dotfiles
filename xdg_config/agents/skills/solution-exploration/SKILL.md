---
name: solution-exploration
description: Compare candidate solutions for a defined problem. Use when establishing design constraints, generating distinct alternatives, or evaluating a minimal baseline and other options for trade-offs, operational risks and unverified assumptions. Skip clarifying the problem or implementing the chosen change.
metadata:
  kind: strategy
---

# Solution exploration

Compare viable engineering solutions for a defined problem. Start with a minimal baseline and make each alternative justify its added costs. For a small reversible change, skip comparison unless the user requests it.

## Establish the design constraints

- Inspect affected code, interfaces, schemas, tests, and active architectural decisions to find invariants that every option must preserve.
- Separate fixed constraints such as external protocols, compatibility guarantees, operational limits, and explicit non-goals from conventions the design may change.

## Generate distinct options

- Include the smallest change that satisfies every constraint. Separate independent choices from alternatives that compete for the same decision. Compare combinations when their interaction affects feasibility or cost, as with cache placement and invalidation across replicas.
- Include keeping the current behavior or deferring the change when either is feasible.
- For each additional layer, such as a proxy, queue, or cache, name a requirement or risk the baseline cannot address and a check that would demonstrate the benefit. Guard against the second-system effect when redesigning a v2 system—reject speculative features, configs, or generic platforms that lack a current requirement.
- Weigh power against analyzable properties when designing abstractions: every added capability (such as Turing-complete configs or unrestricted plugins) sacrifices guarantees and future refactorability. Pre-register where each abstraction can leak under scale, congestion, or partial failure.
- Keep end-to-end guarantees at the endpoints with the information to enforce them. A lower-layer check can improve performance without replacing the final correctness check.
- Challenge apparent either/or choices. Could moving a boundary, buffering work, precomputing a result, or inverting control remove the conflict? Include the new operational cost. Skip this search if both goals are already met.

## Compare trade-offs, risks, and assumptions

- Exclude proven violations and explain why. If no option is confirmed, distinguish missing evidence from conflicting constraints without relaxing hard requirements. Name the check that would settle feasibility. If only one option works, explain why.
- Compare the same scenarios and acceptance criteria across all viable solutions. Respect existing project patterns. Unless requirements say otherwise, prioritize correctness and security, then maintainability, then performance.
- Identify where each design moves complexity rather than eliminating it (such as async watermarks, backpressure, retries, or cross-mechanism recovery). Compare structural coupling (shared schemas, libraries, deployment units), runtime coupling (synchronous calls, coordination, consistency), partial rollout, reversibility, and operational burden.
- Across network or process boundaries, reject implicit single-machine assumptions (reliable network, zero latency, homogeneous topology). Treat retries, timeouts, and hedging as load amplifiers that require end-to-end deadlines, attempt budgets, and idempotency.
- Identify the assumption most likely to reverse the choice. Check it against an authoritative contract or a small authorized experiment. If it remains open, show how each possible result changes the viable options.
- When the user must decide, recommend a viable option if the evidence supports one. Explain what would change the recommendation. If an unresolved trade-off determines the choice, show which option wins under each assumption. Honor explicit requests for neutral comparison.
- Leave changes to scope, guarantees, and costly commitments to the user.

## Examples

**Webhook deduplication.** Require at most one job per `delivery_id` over 24 hours across races, retries, cache eviction, and worker crashes. Drop Redis-only checks or TTL locks that violate this guarantee. Compare viable options: Option A atomically inserts the job (or outbox row) via Postgres `INSERT ... ON CONFLICT (delivery_id) DO NOTHING` with 24-hour retention (minimal baseline); Option B adds a post-commit Redis lookup ahead of Postgres to shed duplicate retry storms.

**Conflicting hard constraints.** When a service requires both zero-downtime schema migration and synchronous strict foreign-key validation on a 200M-row table, report the lock-duration conflict instead of silently dropping a constraint, and present phased backfill trade-offs for the user to decide.

References: Neal Ford, Mark Richards, Pramod Sadalage, and Zhamak Dehghani, *Software Architecture: The Hard Parts*; J. H. Saltzer, D. P. Reed, and D. D. Clark, *End-to-End Arguments in System Design* (ACM TOCS 1984); Frederick P. Brooks Jr., *The Mythical Man-Month*; Joel Spolsky, *The Law of Leaky Abstractions*; L. Peter Deutsch, *Fallacies of Distributed Computing*; Allan MacLean et al., *Questions, Options, and Criteria: Elements of Design Space Analysis*.
