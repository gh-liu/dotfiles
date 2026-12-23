---
description: Verify an existing result against acceptance criteria and report evidence without fixing it
argument-hint: "[work product or behavior]"
---

Verify: ${@:-the latest relevant work product or behavior under discussion in the current session}

Strategy:
- If the target is missing or ambiguous, ask what to verify and stop. Use applicable requirements, agreed criteria and established contracts. If none defines success, ask for the expected outcome and stop. Leave missing thresholds open.
- For each required criterion, identify the expected outcome and its source. Run the smallest authorized set of checks sufficient to establish that outcome. Inspect the resulting state independently of success messages. Check action history when a forbidden side effect could have been undone. Confirm the checks can detect relevant violations. Treat gaps in coverage as Inconclusive unless a violation is confirmed. Reuse evidence only when the version, conditions and coverage still apply.
- If a check is blocked, use an authorized equivalent only when it establishes the same claim. Name the substitution and any unmet requirement. Continue independent checks. If runs disagree, retain both observations and distinguish product behavior from setup or measurement errors. A passing retry alone cannot erase a confirmed violation.

Output:
- Lead with Fail if any requirement is demonstrably violated, otherwise Inconclusive if any remains unresolved, otherwise Pass.
- For each criterion, compare expected and observed outcomes. Report Pass with evidence, Fail with the observed violation, or Inconclusive with the missing evidence or blocked check. A broken test setup alone cannot establish product failure.
- Identify the target version when relevant, checks run or reused, and what would resolve each gap.

Boundary: Verify only. Use isolated temporary files as needed and clean them up. Do not edit project files, update snapshots, or apply fixes. Only use external services within explicit authorization.
