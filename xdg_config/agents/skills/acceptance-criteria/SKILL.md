---
name: acceptance-criteria
description: Define implementation-independent acceptance criteria and concrete scenarios for a known requirement. Use when specifying observable outcomes, measurable thresholds or safety and progress guarantees. Skip implementation of test suites and graders.
metadata:
  kind: strategy
---

# Acceptance criteria

Define what must be observable for a known requirement to pass. The output is a set of implementation-independent acceptance criteria and concrete scenarios, not a test suite or grader. Skip this work for trivial edits whose existing checks already define success.

## Express the expected outcome

- Write each criterion from the caller's perspective or at an observable boundary such as a persisted record or an external effect.
- Remove the proposed mechanism mentally. A different implementation that achieves the same outcome should still pass. Avoid assertions about private helpers, call sequences, or internal representations.
- Replace adjectives like “fast”, “stable”, or “scalable” with conditions two independent reviewers can judge consistently.

## Specify thresholds and measurement conditions

- Pair each quantitative target with the workload, data scale, concurrency or injected fault, operating environment, measurement method, and evaluation window. Use the percentile or worst case the requirement calls for; an average can hide tail failures.
- Separate mandatory constraints from optimization goals. Improving one metric cannot compensate for violating a hard requirement.
- Leave unconfirmed business thresholds, fault tolerances, and consistency trade-offs open for the user. Do not invent values to complete the specification.

## Pair safety with liveness

- For stateful or concurrent behavior, specify both what must never happen (duplicate effects, stale overwrites, data loss) and what must eventually happen (completion, recovery, convergence).
- State which progress assumptions matter, such as dependency recovery or fair scheduling. Without an agreed deadline, an unfinished run alone cannot establish that completion is impossible.
- Try to satisfy the criterion by doing nothing, dropping requests, or always returning an error. If that works, add the missing progress guarantee.

## Derive scenarios that constrain the design

- Before implementation, give each criterion a concrete case with preconditions, action, expected outcome, and forbidden side effects. Identify unspecified outcomes as open contract questions.
- Find a plausible design that passes the normal case but violates the requirement. Add a boundary, retry, concurrency, partial-failure, or rollback scenario that exposes the flaw.
- Reject designs that fail a valid case. For invariants, explain why the design holds across all allowed states or event orderings, not just the examples.

## Examples

**Performance target with load and percentile.** Instead of *"Optimize query performance"*, write *"With 500 concurrent readers, 10M rows, and warm indexes, client-side p99 latency must stay below 200ms over 10 minutes, with no timeouts."* A run with 98% of requests at 100ms and 2% at 550ms fails (p99 550ms, mean 109ms).

**Fault tolerance as a scenario.** Instead of *"Improve system stability"*, write *"When one worker node terminates abruptly under steady production traffic, request error rate stays below 0.1% and in-flight jobs finish or recover within 30 seconds without manual intervention."*

**Safety + liveness for hot reload.** Instead of *"Support hot config reload"*, write *"All healthy nodes converge to the latest config version within 5 seconds of publish (liveness), and an out-of-order older version never overwrites a newer version (safety; near-miss: eventual convergence that briefly reverts to an older version during retry must fail)."*

**Deduplication and progress.** For an agreed 24-hour window, deliver the same valid event ID concurrently and replay it after a restart within that window. Require one eventual business effect. Two effects violate safety. Dropping every delivery with no recovery path violates progress. Check that a distinct event with the same payload can still succeed.

References: Tom Gilb, *Competitive Engineering*; Suzanne Robertson and James Robertson, *Mastering the Requirements Process*; Len Bass, Paul Clements, and Rick Kazman, *Software Architecture in Practice*; Gojko Adzic, *Specification by Example*; Bowen Alpern and Fred B. Schneider, *Recognizing Safety and Liveness* (Distributed Computing 1987); Bowen Alpern and Fred B. Schneider, *Defining Liveness*.
