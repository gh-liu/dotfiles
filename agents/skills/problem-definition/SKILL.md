---
name: problem-definition
description: Define a software problem and observable pass conditions. Use when clarifying an ambiguous request, separating symptoms from proposed fixes, setting scope and constraints, or specifying safety and progress guarantees.
metadata:
  kind: strategy
---

# Problem definition

Define the problem behind a request and what must be observable for it to count as solved, without prescribing a specific implementation. If the problem is already clear, skip straight to specifying pass conditions; if only scoping an ambiguous request, stop at the problem statement and open decisions. Skip this work for trivial edits whose existing checks already define success, and leave step-by-step file and test mapping to implementation planning.

## Discover the need and scope

- Separate confirmed facts, user-reported context, assumptions, and hypotheses; never invent unstated motivations, budgets, workloads, or thresholds.
- Separate the problem, required outcome, and proposed mechanism. Preserve a mechanism the user has mandated. If its purpose is unclear, use one concrete case to distinguish competing needs before comparing alternatives.
- Separate the external environment (where domain rules and external contracts live) from the software under our control, grounding each requirement in observable events and data crossing their interface.
- Define what is in scope, out of scope, and unacceptable (anti-goals such as silent data loss or breaking clients), along with existing guarantees that must hold and how competing quality priorities rank.
- Treat stated time or complexity appetite as a constraint on scope rather than an estimate, and surface high-risk unknowns before committing to a plan.
- Check whether a caller, contract, or small authorized experiment can settle a question; if a cited test is used as evidence of an existing guarantee, verify what it actually asserts rather than relying on its name.
- Ask the user when competing outcomes require a choice about scope, guarantees, or a costly commitment, showing one concrete scenario where the options produce different results.

## State the problem without a fix

- Contrast actual and expected behavior at the affected interface with the smallest triggering input or precondition and its visible consequence. For a new capability, name the task the user cannot complete today and the outcome they need. Call it a regression only when evidence shows the same case used to work.
- State which caller, user, or invariant is affected. If the symptom originates upstream, name the dependency and the behavior still expected of this system.
- Keep an observed symptom separate from an inferred cause so the problem statement remains accurate if new evidence overturns the diagnosis.
- Remove the proposed solution from the draft and re-read it with a different plausible fix in mind. If that fix would solve the reported issue but fail your wording, the statement still prescribes a mechanism. Omit internal names, paths, and patch details unless they are part of the public contract or trigger.

## Specify observable pass conditions

- Write each pass condition at an observable boundary (caller return value, persisted record, or external effect) so any valid alternative implementation can pass. Replace vague adjectives like "fast", "stable", or "scalable" with conditions two independent reviewers can judge consistently.
- Pair every quantitative target with its workload, data scale, concurrency or injected fault, operating environment, measurement method, and evaluation window. Use the percentile or worst case the requirement calls for; an average hides tail failures. Separate hard constraints from optimization goals.
- For stateful or concurrent behavior, pair safety (what must never happen: duplicate effects, stale overwrites, data loss) with liveness (what must eventually happen: completion, recovery, convergence) and state required progress assumptions. Try to satisfy the criterion by doing nothing, dropping requests, or always returning an error; if that passes, add the missing progress guarantee.
- Use concrete scenarios (preconditions, action, expected outcome, forbidden side effects) to stress-test whether each criterion is unambiguous and rejects plausible near-misses. Leave unconfirmed business thresholds, fault tolerances, and consistency trade-offs open for the user.
- Mark which pass conditions can be checked deterministically and which require runtime observation or manual sign-off. See [acceptance examples](references/acceptance-examples.md) for detailed contrasts.

## Examples

**Solution-leaking vs. independent problem.** Instead of *"Problem: `buildFileUrl()` concatenates paths without calling `encodeSegment()`"*, write *"Problem: Opening tracked files whose paths contain `#` or `?` prints `Invalid URL` and opens an empty view; paths containing `%20` decode to spaces and fail with `path not found`."*

**Safety + liveness.** Instead of *"Support hot config reload"*, write *"All healthy nodes converge to the latest config version within 5 seconds of publish (liveness), and an out-of-order older version never overwrites a newer version (safety; near-miss: eventual convergence that briefly reverts to an older version during retry must fail)."*

References: Michael Jackson, *Problem Frames*; Pamela Zave and Michael Jackson, *Four Dark Corners of Requirements Engineering* (ACM TOSEM 1997); Ryan Singer, *Shape Up*; Leslie Lamport, *State the Problem Before Describing the Solution* (ACM SIGSOFT SEN 1978); Tom Gilb, *Competitive Engineering*; Gojko Adzic, *Specification by Example*; Bowen Alpern and Fred B. Schneider, *Recognizing Safety and Liveness* (Distributed Computing 1987).
