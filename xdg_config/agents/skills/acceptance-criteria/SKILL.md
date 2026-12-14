---
name: acceptance-criteria
description: Define observable, falsifiable acceptance criteria independently of implementation before planning or coding. Use when the problem or goal is known but pass/fail conditions, SLO thresholds, invariants, or failure boundaries are vague or missing, rather than when the underlying problem is still undefined, when writing test code, or when building and calibrating an automated eval harness.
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
- State required behavior on boundary, retry, partial-failure, and rollback paths alongside the happy path, naming preconditions and forbidden side effects explicitly.

## Anchor with concrete counterexamples

- Include concrete normal, boundary, and failure examples when prose could admit multiple readings of the same rule.
- Add at least one plausible near-miss counterexample—an implementation that looks reasonable on the happy path but violates a subtle constraint—and confirm the criteria reject it before coding begins.

## Examples

**Performance target with load and percentile.** Instead of *"Optimize query performance"*, write *"Under 500 concurrent reads against a 10M-row dataset with warm indexes, query p99 latency stays below 200ms over a 10-minute window with zero timeout errors (near-miss: reducing mean latency via full-table caching while cold-key p99 exceeds 500ms must fail)."*

**Fault tolerance as a scenario.** Instead of *"Improve system stability"*, write *"When one worker node terminates abruptly under steady production traffic, request error rate stays below 0.1% and in-flight jobs finish or recover within 30 seconds without manual intervention."*

**Safety + liveness for hot reload.** Instead of *"Support hot config reload"*, write *"All healthy nodes converge to the latest config version within 5 seconds of publish (liveness), and an out-of-order older version never overwrites a newer version (safety; near-miss: eventual convergence that briefly reverts to an older version during retry must fail)."*

**Outcome over mechanism for deduplication.** Instead of *"Store processed message IDs in Redis with a 24h TTL"*, write *"A valid event eventually produces its business effect. Concurrent retries or redelivery after a worker restart must not repeat that effect for the same event ID within the 24-hour deduplication window."*

References: Tom Gilb, *Competitive Engineering*; Suzanne Robertson and James Robertson, *Mastering the Requirements Process*; Len Bass, Paul Clements, and Rick Kazman, *Software Architecture in Practice*; Gojko Adzic, *Specification by Example*; Bowen Alpern and Fred B. Schneider, *Recognizing Safety and Liveness* (Distributed Computing 1987).
