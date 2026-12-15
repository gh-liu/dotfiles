---
name: verifier-building
description: Build and calibrate a reusable verifier for candidate outputs. Use when designing feedback for automated search, implementing scoring and verdict logic, guarding against overfitting, or checking a grader against known outcomes.
metadata:
  kind: practice
---

# Verifier building

A verifier is a reusable judge for candidate outputs, such as generated code or summaries. Its own errors matter: it can rank candidates well but still accept a wrong answer. Start from an agreed goal and validate the grader itself, not just a single candidate.

## Decide whether to build a verifier

- Reuse an existing verifier if it already checks the intended claim. Match evaluation cost to the number of candidates and the consequences of a wrong verdict.
- Separate the signal used to guide a search from the independent evidence needed to accept the winner. A fast proxy can be useful for ranking even when it cannot establish correctness.

## Define what the grader observes

- State the claim that a pass must establish, the outcome you can observe, and the source of the expected result. Use a contract, domain invariant, metamorphic relation, independent reference, or expert judgment rather than treating the candidate's behavior as the specification.
- Use a partial verifier when you cannot judge the full claim. State what a pass establishes and what stays unresolved. Ask for domain input when missing knowledge would change which candidates count as valid.

## Implement the scoring and verdict logic

- Measure the actual outcome rather than a surrogate, such as executing a query instead of inspecting its plan. Fix inputs, environment, and seeds so that every candidate runs under the same conditions.
- For a hard constraint, return the violated condition and a reproducible counterexample. For an optimization objective, return a measurement with the workload and conditions that produced it, and repeat noisy measurements to report their spread.
- Check hard constraints before scoring. A favorable score cannot offset a violation.
- Return pass, fail, or inconclusive. A reliably measured breach of a candidate's deadline is a failure. A verifier timeout, broken measurement, or missing evidence that prevents a verdict is inconclusive.

## Prevent overfitting to the grader

- When repeated tuning can improve the proxy without improving the claim, accept on inputs or checks that the search never used. Re-measure the selected candidate there, because the best of many noisy scores overstates its true result.
- Keep held-out inputs hidden from candidates and keep the verifier outside what candidates can edit. Count behavior that special-cases verifier inputs, such as hardcoded expected outputs, as a failure.

## Calibrate the verifier against known outcomes

- Calibrate with a known-good candidate and a plausible near-miss. Check that each gets the expected verdict for the right reason. Include a broken verifier run for the inconclusive path and a different valid implementation if the check might overfit one solution.
- If a wrong candidate passes, add it to the calibration cases and strengthen the evidence. If a valid candidate fails, fix the verifier rather than forcing the candidate to match the reference. Re-run all calibration cases after every verifier change.
- If the verifier works but its verdict does not address the user's goal, revisit the claim.
- Report which calibration cases ran and which verdicts they produced. If you cannot run them, deliver the verifier as unvalidated and name the missing calibration cases.

## Examples

**Query optimization.** Duplicate rows carry business meaning. Compare result multisets against the trusted query on input with duplicates, and compare row order too when the query specifies it. Use the original query as the known-good calibration case and a faster `DISTINCT` variant as the near-miss. Return the input and row counts when a candidate drops rows. Compare latency only for candidates that preserve results, and re-measure the selected candidate on a representative workload if the search used a small proxy workload.

**Model-graded summaries.** No reference summary exists, so narrow the claim to "every statement is supported by the source" and judge it with a model grader as a partial verifier. Calibrate the grader on reviewer-labeled summaries, including a fluent summary with one fabricated figure as the near-miss. Report refusals or malformed grader output as inconclusive, and state that a pass says nothing about coverage.

References: Earl T. Barr et al., *The Oracle Problem in Software Testing: A Survey*; Jason Wei, *Asymmetry of verification and verifier's rule*; René Just et al., *Are Mutants a Valid Substitute for Real Faults in Software Testing?*; Anthropic, *Demystifying evals for AI agents*.
