---
name: verifier-building
description: Build and validate a repeatable verifier, such as an eval, grader, or oracle, that judges candidate solutions against a stated goal. Use when candidate search needs reusable feedback or acceptance relies on an unvalidated proxy, rather than when defining the goal, adding a routine regression check, or comparing design trade-offs.
metadata:
  kind: practice
---

# Verifier building

Build a verifier that gives candidate search usable feedback and shows whether the evidence supports acceptance, because a signal that ranks candidates well can still accept a wrong one. Reuse an existing verifier if it already judges the goal and supports the acceptance decision. Match the cost of the verifier to how often it runs and the consequences of a wrong verdict.

## Choose observable evidence

- State the claim that a pass must establish, the outcome you can observe, and the source of the expected result. Use a contract, domain invariant, metamorphic relation, independent reference, or expert judgment rather than treating the candidate's behavior as the specification.
- Use a partial verifier when you cannot judge the full claim. State what a pass establishes and what stays unresolved. Ask for domain input when missing knowledge would change which candidates count as valid.

## Build the verifier

- Measure the actual outcome rather than a surrogate, such as executing a query instead of inspecting its plan. Fix inputs, environment, and seeds so that every candidate runs under the same conditions.
- For a hard constraint, return the violated condition and a reproducible counterexample. For an optimization objective, return a measurement with the workload and conditions that produced it, and repeat noisy measurements to report their spread.
- Evaluate hard constraints before scores, and do not let a favorable score compensate for a violation. Return pass, fail, or inconclusive, and report verifier errors, timeouts, or missing evidence as inconclusive rather than as candidate failures.
- When repeated tuning can improve the proxy without improving the claim, accept on inputs or checks that the search never used. Re-measure the selected candidate there, because the best of many noisy scores overstates its true result.
- Keep held-out inputs hidden from candidates and keep the verifier outside what candidates can edit. Count behavior that special-cases verifier inputs, such as hardcoded expected outputs, as a failure.

## Validate the verifier

- Run calibration cases: a known-good candidate that must pass and a plausible near-miss that must fail, each for the intended reason. If the verifier might depend on one implementation, add a materially different valid candidate to detect false rejections.
- If a wrong candidate passes, add it to the calibration cases and strengthen the evidence. If a valid candidate fails, fix the verifier rather than forcing the candidate to match the reference. Re-run all calibration cases after every verifier change.
- If the verifier works but its verdict does not address the user's goal, revisit the claim.
- Report which calibration cases ran and which verdicts they produced. If you cannot run them, deliver the verifier as unvalidated and name the missing calibration cases.

## Examples

**Query optimization.** Duplicate rows carry business meaning. Compare result multisets against the trusted query on input with duplicates, and compare row order too when the query specifies it. Use the original query as the known-good calibration case and a faster `DISTINCT` variant as the near-miss. Return the input and row counts when a candidate drops rows. Compare latency only for candidates that preserve results, and re-measure the selected candidate on a representative workload if the search used a small proxy workload.

**Model-graded summaries.** No reference summary exists, so narrow the claim to "every statement is supported by the source" and judge it with a model grader as a partial verifier. Calibrate the grader on reviewer-labeled summaries, including a fluent summary with one fabricated figure as the near-miss. Report refusals or malformed grader output as inconclusive, and state that a pass says nothing about coverage.

References: Earl T. Barr et al., *The Oracle Problem in Software Testing: A Survey*; Jason Wei, *Asymmetry of verification and verifier's rule*; René Just et al., *Are Mutants a Valid Substitute for Real Faults in Software Testing?*; Anthropic, *Demystifying evals for AI agents*.
