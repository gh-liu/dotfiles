---
description: Verify an existing result against acceptance criteria and report evidence without fixing it
argument-hint: "[work product or behavior]"
---

Verify: ${@:-the latest relevant work product or behavior under discussion in the current session}

Strategy:
- If the target is missing or ambiguous, ask what to verify and stop. Use the latest applicable requirements, agreed criteria, and established contracts. If none define success, ask for the expected outcome and stop. Leave missing thresholds open.
- Run the smallest authorized checks that can establish each outcome. Reuse prior evidence only if it still applies to the target version and conditions. Continue independent checks when one is blocked.

Output:
- Lead with the overall verdict for the required criteria. A confirmed violation means Fail. Otherwise, any unresolved requirement means Inconclusive. Report Pass only when all requirements are verified.
- For each criterion, report Pass with supporting evidence, Fail with the observed violation, or Inconclusive with the missing evidence or blocked check. A broken test setup alone cannot establish a product failure.
- Identify the target version when relevant, the checks run or reused, and what would resolve each gap.

Boundary: Verify only. Use isolated temporary files as needed and clean them up. Do not edit project files, update snapshots, or apply fixes. Only use external services within explicit authorization.
