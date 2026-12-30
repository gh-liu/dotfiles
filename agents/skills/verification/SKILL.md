---
name: verification
description: Verify whether an existing result satisfies established requirements without fixing it. Use when gathering sufficient evidence to assign Pass, Fail, or Inconclusive verdicts per criterion and report coverage gaps. Skip test authoring and root-cause diagnosis.
metadata:
  kind: practice
  uses: problem-definition, behavior-testing
---

# Verification

Determine whether an existing work product or behavior satisfies each applicable requirement and report an evidence-backed verdict. Use this when the deliverable is an objective pass/fail assessment rather than writing new test suites, diagnosing root causes, or building reusable graders. Verification itself does not grant permission to edit project files or fix failures.

## Establish the claim

- Identify the exact target, version or state under check, operating conditions, and the source of each applicable requirement, agreed criterion, or contract.
- If the target is unclear or nothing defines success, ask for the missing input and stop. Never treat the current implementation as its own specification, and never infer `Pass` from an empty criterion set.
- Leave unspecified thresholds open. When some requirements are clear and others remain open, verify what can be decided and mark unresolved items explicitly.

## Collect sufficient evidence

- For each criterion, map the expected observable outcome and run the smallest authorized set of checks sufficient to establish it.
- For test-backed claims, identify the observable behavior the check exercises and a violation it would detect. For performance claims, require comparable workload, build/environment conditions, failure or timeout counts, and uncertainty evidence before assigning `Pass`.
- Inspect actual resulting state independently of exit summaries or agent success messages.
- When a requirement forbids a side effect that could have been performed and later undone, check action history or audit logs in addition to final state.
- Confirm the checks can detect relevant violations rather than passing vacuously; when relying on a custom or reusable grader, calibrate it with a known-good case, a plausible near-miss, and a broken-run case so false accepts and inconclusive paths behave as expected.
- Reuse prior evidence only when the target version, conditions, and coverage still apply.

## Handle gaps and conflicting runs

- If a check is blocked, continue independent checks. Use an authorized substitute only when it establishes the same claim, and disclose the substitution plus any remaining gap.
- Retain conflicting observations across runs. Distinguish product violations from test-setup, environment, or measurement errors.
- A passing retry alone never erases a confirmed violation.

## Assign verdicts

| Verdict | Condition |
| --- | --- |
| `Fail` | Reliable evidence demonstrates a requirement is violated |
| `Inconclusive` | No violation is confirmed, but evidence is missing, coverage is partial, or a check is blocked |
| `Pass` | Sufficient, applicable evidence establishes that the requirement holds |

- Overall verdict follows strict precedence: any confirmed violation yields `Fail`; otherwise any unresolved requirement yields `Inconclusive`; `Pass` requires verified evidence for every required criterion.
- A broken test setup or missing environment alone cannot establish product `Fail`; report it as `Inconclusive`.

## Report evidence and limits

- Lead with the overall verdict, target version, and checks run or reused.
- For each criterion, report the expected outcome, source, observed outcome, verdict, and what would resolve any gap.

## Examples

**Mixed failure and blocked check.** One check cannot start because a staging credential is absent (`Inconclusive`), while another reproduces a duplicate charge (`Fail`). The overall verdict is `Fail`.

**Undone forbidden side effect.** A read-only task leaves `git status` clean, but command logs show it edited and later reverted a tracked file. Inspecting history exposes the violation that final state alone hides.

**Stale evidence.** Tests passed on commit A, then a follow-up edit touched the serialization path. Prior results do not establish `Pass` for commit B.

References: Titus Winters et al., *Software Engineering at Google*; ETSI ES 201 873-1 §24.1; NASA Systems Engineering Handbook, *Appendix I: Verification and Validation Plan Outline*; Earl T. Barr et al., *The Oracle Problem in Software Testing: A Survey*.
