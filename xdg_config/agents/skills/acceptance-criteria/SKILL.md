---
name: acceptance-criteria
description: Define observable pass/fail criteria, thresholds, and invariants. Use when success is ambiguous or when deriving test cases to constrain a design, rather than implementing tests or building a grader.
metadata:
  kind: strategy
---

# Acceptance criteria

Translate a known problem or goal into falsifiable, implementation-independent pass/fail conditions before planning or coding, so execution and verification target the intended outcome instead of rationalizing whatever code gets written. Skip this framing for trivial, self-evident edits where an existing deterministic check already defines done.

## Separate outcome from mechanism

- Answer "how do we know the problem is solved?" separately from "what is wrong?" and "how will we build it?"; mentally delete the proposed implementation and rewrite any criterion that breaks under an alternative mechanism.
- Express criteria at the caller, persistence, or observable-effect boundary rather than internal helpers, data structures, or call sequences.
- Replace unfalsifiable adjectives ("faster", "more stable", "cleaner", "scalable") with concrete pass/fail outcomes that two independent reviewers would grade the same way.

## Operationalize thresholds and environment

- Pair every quantitative target (throughput, latency, availability, memory, error rate) with its stimulus and operating environment: workload shape, data scale, concurrency or injected fault, statistical measure (percentile or worst case over mean), evaluation window, and measurement method.
- Distinguish hard constraints (must never fail, no compensation allowed) from optimization targets (improve while holding hard constraints intact).
- Mark unestablished business thresholds, fault tolerances, or consistency trade-offs as open questions for the user instead of inventing plausible-sounding numbers.

## Pair safety with liveness

- For stateful, concurrent, or distributed behavior, specify both safety properties (what bad state must never occur, such as duplicate side effects, stale overwrites, or silent data loss) and liveness properties (what good state must eventually occur, such as convergence or completion within a bound).
- Check for trivial passes: if a no-op, permanent error, or dropped request would satisfy the safety rule alone, add the companion liveness or progress criterion.

## Derive test cases as design constraints

- Before designing the implementation, turn each criterion into concrete cases. State the relevant preconditions, actions, expected observable outcomes, and forbidden side effects. Treat unspecified outcomes as open contract questions.
- Start with the normal path. Identify at least one plausible implementation that passes it but violates a constraint. Choose a boundary, retry, concurrency, partial-failure, or rollback case that exposes the violation.
- Reject designs that fail a valid case. For invariants, explain why the design holds across all allowed states or event orderings, not just the examples.

## Examples

**Performance target with load and percentile.** Instead of *"Optimize query performance"*, write *"With 500 concurrent readers, 10M rows, and warm indexes, client-side p99 latency must stay below 200ms over 10 minutes, with no timeouts."* A run with 98% of requests at 100ms and 2% at 550ms fails (p99 550ms, mean 109ms).

**Fault tolerance as a scenario.** Instead of *"Improve system stability"*, write *"When one worker node terminates abruptly under steady production traffic, request error rate stays below 0.1% and in-flight jobs finish or recover within 30 seconds without manual intervention."*

**Safety + liveness for hot reload.** Instead of *"Support hot config reload"*, write *"All healthy nodes converge to the latest config version within 5 seconds of publish (liveness), and an out-of-order older version never overwrites a newer version (safety; near-miss: eventual convergence that briefly reverts to an older version during retry must fail)."*

**Outcome over mechanism for deduplication.** Instead of *"Store processed message IDs in Redis with a 24h TTL"*, write *"A valid event eventually produces its business effect. Concurrent retries or redelivery after a worker restart must not repeat that effect for the same event ID within the 24-hour deduplication window." Deliver the same ID twice concurrently before either attempt finishes. Expect exactly one effect: two expose a race, and zero exposes a design that drops both deliveries.*

References: Tom Gilb, *Competitive Engineering*; Suzanne Robertson and James Robertson, *Mastering the Requirements Process*; Len Bass, Paul Clements, and Rick Kazman, *Software Architecture in Practice*; Gojko Adzic, *Specification by Example*; Bowen Alpern and Fred B. Schneider, *Recognizing Safety and Liveness* (Distributed Computing 1987).
