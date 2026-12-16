---
name: failure-diagnosis
description: Diagnose unexplained software failures. Use when investigating why a test fails or a regression occurs, distinguishing competing causes with runtime evidence, and reporting the confirmed cause or remaining hypotheses.
metadata:
  kind: strategy
---

# Failure diagnosis

Diagnose an unexplained failure by finding where execution first diverges from the contract and which cause explains it. If primary evidence already confirms the cause, skip diagnosis and proceed to reporting or fixing.

## Trace to the first divergence

- Separate the visible symptom from the first infected state and the underlying defect; inspect actual runtime state before theorizing, and compare a passing run against a minimal failing input when feasible.
- Follow the triggering path from a known-good boundary to the earliest contract violation, bisecting execution, input space, or regression commits when the search space is large.
- When high-level behavior defies explanation within the current layer, suspect an abstraction leak and inspect one layer down (query plan, network/TLS, filesystem, syscall, or runtime) instead of inventing explanations inside the wrapper.

## Falsify competing hypotheses

- List plausible causes, then run the smallest read-only check that can rule one out. If a temporary probe requires edits, propose it instead of applying it in a read-only task. When edits are authorized, remove only your own instrumentation afterward.
- Discard hypotheses contradicted by evidence rather than patching them with unverified assumptions.
- For intermittent or timing-sensitive failures, treat a single non-reproducing run as inconclusive rather than falsification.

## Report the causal chain

- Confirm the root cause explains all observed symptoms rather than only one; lead with that cause and trace the chain to each symptom, noting ruled-out alternatives and the trigger condition a regression check should cover.
- If a blocker prevents confirmation, name the remaining candidate causes and the discriminating check needed to separate them.

## Examples

**Symptom vs. first divergence.** Checkout throws `NullPointerException` while formatting the receipt. Tracing backward shows `discountRule` becomes `null` during cart deserialization when an expired coupon is present, making deserialization the first divergence.

**Minimal discriminating check.** Two hypotheses explain 502 errors after a deploy: upstream timeout or a missing TLS CA bundle. Inspecting one proxy error log entry distinguishes `upstream timed out` from `x509: certificate signed by unknown authority` before reading application code.

References: Andreas Zeller, *Why Programs Fail* (and *Isolating Cause-Effect Chains from Computer Programs*, FSE 2002); David J. Agans, *Debugging*; Joel Spolsky, *The Law of Leaky Abstractions*.
