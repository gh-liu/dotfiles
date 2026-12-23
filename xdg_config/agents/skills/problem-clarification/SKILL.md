---
name: problem-clarification
description: Clarify ambiguous software requirements and state the problem before choosing a solution. Use when identifying the underlying need, resolving scope and priorities with the user, confirming constraints and expected outcomes through concrete scenarios, or drafting a problem statement that contrasts the observed symptom with expected behavior independent of a diagnosis or fix.
metadata:
  kind: strategy
---

# Problem clarification

Clarify the need behind an ambiguous request before comparing solutions, and state the resulting problem so it stands without a proposed fix. Use the code, documentation, and tests to distinguish established constraints from questions only the user can answer. Once the goal and scope are clear, carry remaining testable assumptions into the next authorized step. For clarification alone, return the agreed outcome and any open decisions.

## Discover the need behind the request

- Separate confirmed facts, user-reported context, assumptions, and hypotheses; never invent unstated motivations, budgets, workloads, or thresholds.
- Separate the problem, required outcome and proposed mechanism. Preserve a mechanism the user has mandated. If its purpose is unclear, use a recent concrete case to distinguish competing needs before comparing alternatives.
- Separate the external environment (where domain rules and external contracts live) from the software under our control. Distinguish current environment behavior from post-change requirements, grounding each requirement in observable events and data crossing their interface.

## Resolve scope and priority questions with the user

- Define what is in scope, out of scope, and unacceptable (anti-goals such as silent data loss or breaking clients), along with existing guarantees that must hold and how competing quality priorities rank.
- Treat stated time or complexity appetite as a constraint on scope rather than an estimate: preserve the core outcome, cut optional work, or propose simpler alternatives when scope exceeds it.
- Surface high-risk unknowns (rabbit holes) to investigate, contain, or defer before committing to a plan.
- Check whether a caller, contract, or small authorized experiment can settle the question. Ask the user when competing outcomes require a choice about scope, guarantees, or a costly commitment.
- Use a reversible default for implementation details. When a decision belongs to the user, show one concrete scenario where the options produce different results.

## Confirm the requirements through scenarios

- Express key requirements as concrete normal, boundary, and failure scenarios (using `Given / When / Then` when helpful) at the observable interface, marking unestablished thresholds or invariants open.
- If a test is cited as evidence of an existing guarantee, check what it actually asserts, not just its name.
- Respond in natural language with only the elements needed for the next decision, keeping process labels (`Step 1`, checklist scores, framework names) out of the response.
- Create or edit documentation files only when requested or required by repository conventions, updating an existing document or one consolidated file rather than splitting boilerplate specs.

## State the problem

- Contrast actual and expected behavior at the affected interface. Include the smallest triggering input or precondition and the visible consequence. One sentence may suffice for a self-evident defect.
- For a new capability, name the task the user cannot complete today and the outcome they need. Call it a regression only when there is evidence that the same case used to work.
- State which caller, user, or invariant is affected. If the symptom originates upstream, name the dependency and the behavior still expected of this system.
- Keep an observed symptom separate from an inferred cause. If new evidence overturns the diagnosis, the problem statement should still be accurate.
- Remove the solution from the draft. If nothing remains except “we lack X”, describe the observable consequence of lacking X. Omit internal names, paths, and patch details unless they are part of the public contract or trigger.
- When a solution section is requested, explain separately how the fix satisfies the stated correctness conditions. Do not use a diff summary as the problem statement.
- Re-read the draft with a different plausible fix in mind. If that fix would solve the reported issue but not satisfy your wording, the statement still prescribes a mechanism.

## Examples

**Solution-shaped request.** For “Move session storage to MongoDB,” check whether migration is already decided. If it is, clarify which session guarantees must survive the move. If it is a suggestion, use a representative workload to distinguish throughput limits from schema constraints.

**Boundary interface vs. requirement.** In `Agent --[heartbeat event]--> Monitoring Service --[status]--> Operator`, heartbeat events are the interface mechanism, while accurate failure detection is the requirement.

**Concrete clarification question.** Instead of `"What consistency do you need?"`, ask `"A write succeeds, but the read replica is two seconds behind. Should the next read wait, return stale data, or fail?"`

**Solution-leaking vs. independent problem.** Instead of *"Problem: `buildFileUrl()` concatenates paths without calling `encodeSegment()`"*, write *"Problem: Opening tracked files whose paths contain `#` or `?` prints `Invalid URL` and opens an empty view; paths containing `%20` decode to spaces and fail with `path not found`."*

**A proposed TTL leaves two questions open.** “Cache results for 60 seconds” establishes neither throttling nor a freshness budget. Check what actually fails and how stale data may be. If logs show rate limits but the freshness requirement is unknown, describe the throttled reads and leave that limit open.

**Observation vs. diagnosis.** Two checkout log entries may describe a single attempt. Confirm that two charges settled against the same purchase before reporting a duplicate charge. Treat a changed idempotency key as a possible cause until the retry path explains both charges.

References: Michael Jackson, *Problem Frames*; Pamela Zave and Michael Jackson, *Four Dark Corners of Requirements Engineering* (ACM TOSEM 1997); Ryan Singer, *Shape Up*; GOV.UK, *Using In-Depth Interviews*; Leslie Lamport, *State the Problem Before Describing the Solution* (ACM SIGSOFT SEN 1978); Pieter Hintjens, *Social Architecture* (C4); Nicolas Bettenburg et al., *What Makes a Good Bug Report?*.
