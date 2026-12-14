---
name: failure-diagnosis
description: Distinguish competing causes of a failure using observable evidence. Use when a test fails, a regression appears, or runtime behavior diverges from expectations and the cause is still unknown, rather than when implementing a fix for a confirmed cause or isolating a factor's effect in a controlled comparison.
metadata:
  kind: strategy
---

# Failure diagnosis

Distinguish competing causes of a failure using falsifying evidence before proposing or implementing a fix. If primary evidence already confirms the cause, skip further diagnosis and proceed to reporting or fixing.

## Trace to the first divergence

- Separate the visible symptom from the first infected state and the underlying defect; inspect actual runtime state before theorizing, and compare a passing run against a minimal failing input when feasible.
- Follow the triggering path from a known-good boundary to the earliest contract violation, bisecting execution, input space, or regression commits when the search space is large.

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

References: Andreas Zeller, *Why Programs Fail* (and *Isolating Cause-Effect Chains from Computer Programs*, FSE 2002); David J. Agans, *Debugging*.
