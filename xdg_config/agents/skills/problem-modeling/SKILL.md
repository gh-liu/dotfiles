---
name: problem-modeling
description: Model ambiguous software engineering problems before committing to a solution. Use when requirements, scope, system boundaries, or acceptance criteria are unclear, or when a request proposes a solution without defining the underlying problem, rather than when the goal is already clear enough to read code, diagnose a failure, compare technical designs, or implement directly.
metadata:
  kind: strategy
---

# Problem modeling

Frame ambiguous software engineering requests as bounded, testable problems grounded in code, documentation, and tests before committing to a solution. Skip modeling when the goal, scope, and acceptance criteria are already clear.

## Frame the problem and boundaries

- Separate confirmed facts, user-reported context, assumptions, and hypotheses; never invent unstated motivations, budgets, workloads, or thresholds.
- Distinguish the problem (what is wrong or missing), the requirement (what condition must hold), and the solution (how the system changes). For solution-shaped requests, reconstruct the underlying problem as a testable hypothesis without dismissing the proposal, and verify it does not treat a symptom as a root cause.
- Separate the external environment (where domain rules and external contracts live) from the software under our control. Distinguish current environment behavior from post-change requirements, grounding each requirement in observable events and data crossing their interface.

## Bound scope and resolve uncertainty

- Define what is in scope, out of scope, and unacceptable (anti-goals such as silent data loss or breaking clients), along with existing guarantees that must hold and how competing quality priorities rank.
- Treat stated time or complexity appetite as a constraint on scope rather than an estimate: preserve the core outcome, cut optional work, or propose simpler alternatives when scope exceeds it, and surface high-risk unknowns (rabbit holes) to investigate, contain, or defer.
- Ask the user only when available evidence cannot settle an unknown that would change architecture, interfaces, data semantics, or testing, or be costly to reverse; propose reasonable defaults for reversible decisions, and ask one concrete scenario question at a time instead of an abstract questionnaire.

## Specify and communicate outcomes

- Express key requirements as concrete normal, boundary, and failure scenarios (using `Given / When / Then` when helpful), plus invariants and measurable criteria with unestablished numbers marked open.
- Before handoff, distinguish **deterministic checks** from **semantic checks**. For example, verify directly that a cited test exists; then read its assertions to judge whether they support the claimed behavior. Check the evidence the handoff relies on, not whether it follows a template.
- If it is unclear whether an unknown blocks the proposed next action, an optional decision model can classify that specific unknown as `blocking`, `non_blocking`, or `insufficient_evidence` given the request, relevant evidence, and next action. Use its answer to guide review, not to authorize implementation. Without an authorized model or a usable answer, judge from the evidence directly; leave the question open if the evidence cannot settle it.
- Stop modeling once remaining unknowns have safe defaults or an explicit validation plan. Respond in natural language with only the elements needed for the next decision, keeping process labels (`Step 1`, checklist scores, framework names) out of the response.
- Create or edit documentation files only when requested or required by repository conventions, updating an existing document or one consolidated file rather than splitting boilerplate specs.

## Examples

**Solution-shaped request.** `"Move session storage from MySQL to MongoDB"` may reflect an unverified hypothesis that current storage cannot meet write throughput or schema flexibility needs—reconstruct that underlying constraint before evaluating databases.

**Boundary interface vs. requirement.** In `Agent --[heartbeat event]--> Monitoring Service --[status]--> Operator`, heartbeat events are the interface mechanism, while accurate failure detection is the requirement.

**Concrete clarification question.** Instead of `"What consistency do you need?"`, ask `"A write succeeds, but the read replica is two seconds behind. Should the next read wait, return stale data, or fail?"`

References: Michael Jackson, *Problem Frames*; Pamela Zave and Michael Jackson, *Four Dark Corners of Requirements Engineering* (ACM TOSEM 1997); Donald C. Gause and Gerald M. Weinberg, *Exploring Requirements*; Ryan Singer, *Shape Up*.
