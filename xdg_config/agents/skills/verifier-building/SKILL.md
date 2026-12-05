---
name: verifier-building
description: Build and check a repeatable way to judge candidate solutions against a stated goal. Use when candidate search needs reusable feedback or acceptance relies on an unvalidated proxy, rather than when defining the goal, adding a routine regression check, or comparing design trade-offs.
metadata:
  kind: practice
---

# Verifier building

Build a verifier that gives candidate search usable feedback and shows whether the evidence supports acceptance. Reuse an existing check if it already serves both the claim and the decision. Match the cost of the check to how often it will run and the consequences of a wrong verdict.

## Choose observable evidence

- Identify the claim, the outcome you can observe, and the source of the expected result. Use a contract, domain invariant, independent reference, or expert judgment rather than treating the candidate's behavior as the specification.
- Use a partial check when you cannot judge the full claim. State what a pass establishes and what stays unresolved. Ask for domain input when missing knowledge would change which candidates count as valid.

## Build the check

- Connect the check to the actual outcome and make it repeatable across candidates. For a hard constraint, return the violated condition and a reproducible counterexample. For an optimization objective, return a comparable measurement with the workload and conditions that produced it.
- Keep acceptance independent of a search proxy when repeated tuning can improve the proxy without improving the target. Do not let a favorable score compensate for a violated constraint. Report insufficient evidence separately from a candidate failure.

## Check the verifier

- Run a known-good candidate and a plausible near-miss. Confirm that they pass and fail for the intended reasons. If the check might depend on one implementation, run a materially different valid candidate to detect false rejections.
- If a wrong candidate passes, strengthen the evidence. If a valid candidate fails, fix the check rather than forcing the candidate to match the reference. If the check is working but its verdict does not address the user's goal, revisit the claim.
- Report which calibration cases ran and which verdicts they produced. If you cannot run them, deliver the verifier as unvalidated and name the missing check.

## Examples

**Query optimization.** Duplicate rows carry business meaning. Compare result multisets against the trusted query on input with duplicates. Run the original as a positive control and a faster `DISTINCT` variant as a negative control. Return the input and row counts when the variant drops rows. Compare latency only for candidates that preserve results; confirm the selected candidate on a representative workload if the search used a small proxy workload.

References: Earl T. Barr et al., *The Oracle Problem in Software Testing: A Survey*; Jason Wei, *Asymmetry of verification and verifier’s rule*; René Just et al., *Are Mutants a Valid Substitute for Real Faults in Software Testing?*; Anthropic, *Demystifying evals for AI agents*.
