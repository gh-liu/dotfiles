---
name: debugging
description: Diagnose the root cause of a software failure or regression. Use when isolating a failure trigger or testing competing causes against code, logs, traces, or runtime conditions. Skip explaining normal behavior.
metadata:
  kind: strategy
  uses: code-reading
---

# Debugging

Trace each unexplained failure to the first divergence from its contract. On read-only diagnosis requests, stop at the confirmed cause; in an authorized fix, establish the first divergence before editing. If primary evidence already establishes the cause, report it directly.

## Trace to the first divergence

- Separate the visible symptom from the first infected state and the underlying defect; inspect actual runtime and external observability evidence (logs, metrics, traces, alert timelines, recent deploys, and dependency health) before theorizing, and compare a passing run against a minimal failing input when feasible.
- When behavior differs across environments (e.g., local passes while staging or production fails), diff environment variables, configs, feature flags, dependency or runtime versions, data state, permissions, clocks, and network/DNS/TLS before assuming a code bug.
- Distinguish code defects from config/environment changes, corrupt data/state, and external dependency failures before proposing code edits.
- Follow the triggering path from a known-good boundary to the earliest contract violation. Bisect long traces when the violation persists downstream. When bisecting revisions, use the same failure predicate throughout. Treat untestable revisions as unknown and report the remaining range if they prevent isolation.
- Minimize a failing input by removing parts while preserving the original failure; for load- or concurrency-dependent failures, preserve the triggering concurrency, arrival pattern, and resource constraints. When a regression stems from mixed edits, isolate the minimal causal edit set—reversing coupled edits together when single-edit removal misleads—and test the proposed mechanism separately before attributing the cause.
- When high-level behavior defies explanation within the current layer, suspect an abstraction leak and inspect one layer down (query plan, network/TLS, filesystem, syscall, or runtime) instead of inventing explanations inside the wrapper.

## Falsify competing hypotheses

- List plausible causes, then run the smallest read-only check that can rule one out. If a temporary probe requires edits, propose it instead of applying it in a read-only task. When edits are authorized, remove only your own instrumentation afterward.
- Before running a probe, predict how the competing explanations would differ. Discard contradicted hypotheses. If all predict the observed result, change the observation point or vary a single input before repeating the probe.
- For intermittent or timing-sensitive failures, treat a single non-reproducing run as inconclusive rather than falsification.

## Report the causal chain

- Group symptoms by trigger and execution path. Trace each confirmed cause to the symptoms it explains. Check whether the same evidence holds for the other groups before attributing them to that cause.
- For unresolved symptoms, name the remaining hypotheses and the check that would distinguish them. Report what a regression test should reproduce for each confirmed cause.

## Examples

**Symptom vs. first divergence.** Checkout throws `NullPointerException` while formatting the receipt. Tracing backward shows `discountRule` becomes `null` during cart deserialization when an expired coupon is present; if the cart contract requires a non-null rule, deserialization is the first divergence (otherwise the formatter's non-null assumption is).

**Same status, different failures.** Some 502s log `upstream timed out` and others log `x509: certificate signed by unknown authority`. Correlate each group with its upstream and deployment instance. Verify the certificate chain for TLS failures and trace where timed-out requests stalled. A certificate fix alone leaves the timeouts unexplained.

References: Andreas Zeller, *Why Programs Fail* and *Isolating Cause-Effect Chains from Computer Programs*; David J. Agans, *Debugging*; Joel Spolsky, *The Law of Leaky Abstractions*; Andreas Zeller and Ralf Hildebrandt, *Simplifying and Isolating Failure-Inducing Input*.
