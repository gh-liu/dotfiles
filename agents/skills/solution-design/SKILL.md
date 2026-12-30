---
name: solution-design
description: Develop and compare engineering solutions to a defined problem. Use when establishing design constraints, generating distinct alternatives including a minimal baseline, or comparing qualitative trade-offs and feasibility risks. Skip formal scoring or structured ranking of a fixed shortlist.
metadata:
  kind: strategy
---

# Solution design

Compare viable engineering solutions for a defined problem. Scale investigation and option depth to the stakes and reversibility of the decision: for a small reversible change with one obvious approach, skip comparison unless requested; for open-ended questions, focus on the few genuinely distinct options and stop investigating once additional reads would not change viability or trade-offs.

## Establish the design constraints

- Identify the decision to be made and inspect affected code, interfaces, schemas, tests, and active architectural decisions to find invariants every option must preserve.
- Reconcile user constraints and non-goals with code, contracts, and relevant external evidence. Separate fixed constraints (external protocols, compatibility guarantees, operational limits, explicit non-goals) from conventions the design may change.

## Generate distinct options

- Include the smallest change that satisfies every hard constraint, and include keeping the current behavior or deferring the change when either remains feasible.
- Separate independent choices from mutually exclusive alternatives. Show compatible combinations only when their interaction changes feasibility or trade-offs, as with cache placement and invalidation across replicas.
- For each added layer (proxy, queue, cache, abstraction), name the requirement or risk the baseline cannot address and a check that would demonstrate the benefit. Guard against second-system scope creep—reject speculative features or generic platforms without a current requirement.
- Weigh expressive power against analyzable properties: added flexibility (such as Turing-complete configs or unrestricted plugins) trades away guarantees and future refactorability. Note where each abstraction can leak under scale, congestion, or partial failure.
- Keep end-to-end guarantees at the endpoints with the information to enforce them; lower-layer checks may optimize performance without replacing the final correctness check.
- Challenge apparent either/or choices (moving a boundary, buffering, precomputing, inverting control) when neither side meets the goal, accounting for the new operational cost.

## Compare trade-offs, risks, and assumptions

- Distinguish confirmed feasible options, proven constraint violations (excluded with reasons), and unverified candidates. If only one option fits, explain why. If none is confirmed, separate conflicting constraints from missing evidence and name what would settle feasibility without silently relaxing hard requirements.
- Compare viable options side by side against the same criteria and scenarios, explaining the mechanism behind each material trade-off and likely failure conditions. Unless requirements say otherwise, prioritize correctness and security, then maintainability, then performance.
- Identify where each design moves complexity rather than eliminating it (async watermarks, backpressure, retries, cross-mechanism recovery). Compare authoritative write ownership, concurrency consistency, coupling, cross-version compatibility, partial rollout, reversibility, and operational burden.
- Across network or process boundaries, reject implicit single-machine assumptions. Use end-to-end deadlines to bound waiting, and treat retries, hedging, or re-execution after ambiguous timeouts as load amplifiers requiring attempt budgets and idempotency.
- Test the assumption most likely to eliminate an option or reverse the choice against available read-only evidence or a small authorized experiment. When it remains open, show how each outcome changes viability.
- When prioritizing multiple candidate tracks under limited budget, sequence by dependency blockage, expected impact, reversibility, and uncertainty reduction—preferring cheap checks that settle key unknowns and explicitly stating what to defer or stop and what evidence would trigger reprioritization.
- Include a minimal diagram only when component boundaries or control/data flow differ materially; omit it for local or parametric differences.
- Honor explicit requests for neutral comparison; otherwise state which viable option the evidence supports and what new finding would reverse that recommendation.

## Examples

**Webhook deduplication.** Require at most one job per `delivery_id` over 24 hours across races, retries, cache eviction, and worker crashes. Exclude Redis-only checks or TTL locks that violate this guarantee. Compare viable options: Option A atomically inserts the job (or outbox row) via Postgres `INSERT ... ON CONFLICT (delivery_id) DO NOTHING` with 24-hour retention (minimal baseline); Option B adds a post-commit Redis lookup ahead of Postgres to shed duplicate retry storms.

**Conflicting hard constraints.** When a service requires both zero-downtime schema migration and synchronous strict foreign-key validation on a 200M-row table, first verify the target database's actual lock mode for constraint validation. If it acquires a blocking table lock that violates the downtime budget, report the conflict instead of silently dropping a constraint, and compare phased backfill options for the user to decide.

References: Neal Ford, Mark Richards, Pramod Sadalage, and Zhamak Dehghani, *Software Architecture: The Hard Parts*; J. H. Saltzer, D. P. Reed, and D. D. Clark, *End-to-End Arguments in System Design*; Frederick P. Brooks Jr., *The Mythical Man-Month*; Joel Spolsky, *The Law of Leaky Abstractions*; L. Peter Deutsch, *Fallacies of Distributed Computing*; Allan MacLean et al., *Questions, Options, and Criteria: Elements of Design Space Analysis*.
