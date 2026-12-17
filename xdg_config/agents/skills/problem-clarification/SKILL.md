---
name: problem-clarification
description: Clarify ambiguous software requirements before choosing a solution. Use when identifying the underlying need, resolving scope and priorities with the user, or confirming constraints and expected outcomes through concrete scenarios.
metadata:
  kind: strategy
---

# Problem clarification

Clarify the need behind an ambiguous request before comparing solutions. Use the code, documentation, and tests to distinguish established constraints from questions only the user can answer. Stop when the goal and scope are clear and remaining uncertainties have safe defaults or an explicit validation plan.

## Discover the need behind the request

- Separate confirmed facts, user-reported context, assumptions, and hypotheses; never invent unstated motivations, budgets, workloads, or thresholds.
- Separate the problem, required outcome and proposed mechanism. Preserve a mechanism the user has mandated. If its purpose is unclear, use a recent concrete case to distinguish competing needs before comparing alternatives.
- Separate the external environment (where domain rules and external contracts live) from the software under our control. Distinguish current environment behavior from post-change requirements, grounding each requirement in observable events and data crossing their interface.

## Resolve scope and priority questions with the user

- Define what is in scope, out of scope, and unacceptable (anti-goals such as silent data loss or breaking clients), along with existing guarantees that must hold and how competing quality priorities rank.
- Treat stated time or complexity appetite as a constraint on scope rather than an estimate: preserve the core outcome, cut optional work, or propose simpler alternatives when scope exceeds it.
- Surface high-risk unknowns (rabbit holes) to investigate, contain, or defer before committing to a plan.
- Ask the user only when available evidence cannot settle an unknown that changes architecture, interfaces, data semantics, or testing, or is costly to reverse.
- Propose reasonable defaults for reversible decisions, and ask one concrete scenario question at a time instead of an abstract questionnaire.

## Confirm the requirements through scenarios

- Express key requirements as concrete normal, boundary, and failure scenarios (using `Given / When / Then` when helpful) at the observable interface, marking unestablished thresholds or invariants open.
- If a test is cited as evidence of an existing guarantee, check what it actually asserts, not just its name.
- Respond in natural language with only the elements needed for the next decision, keeping process labels (`Step 1`, checklist scores, framework names) out of the response.
- Create or edit documentation files only when requested or required by repository conventions, updating an existing document or one consolidated file rather than splitting boilerplate specs.

## Examples

**Solution-shaped request.** For “Move session storage to MongoDB,” check whether migration is already decided. If it is, clarify which session guarantees must survive the move. If it is a suggestion, use a representative workload to distinguish throughput limits from schema constraints.

**Boundary interface vs. requirement.** In `Agent --[heartbeat event]--> Monitoring Service --[status]--> Operator`, heartbeat events are the interface mechanism, while accurate failure detection is the requirement.

**Concrete clarification question.** Instead of `"What consistency do you need?"`, ask `"A write succeeds, but the read replica is two seconds behind. Should the next read wait, return stale data, or fail?"`

References: Michael Jackson, *Problem Frames*; Pamela Zave and Michael Jackson, *Four Dark Corners of Requirements Engineering* (ACM TOSEM 1997); Ryan Singer, *Shape Up*; GOV.UK, *Using In-Depth Interviews*.
