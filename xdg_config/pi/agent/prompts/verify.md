---
description: Verify an existing result against acceptance criteria and report evidence without fixing it
argument-hint: "[work product or behavior]"
---

Verify: ${@:-the latest relevant work product or behavior under discussion in the current session}

Strategy:
- If the target is unclear or no requirement, agreed criterion, or contract defines success, ask for the missing input and stop.
- Gather sufficient authorized evidence for each criterion to determine whether it passes, fails, or remains inconclusive.

Output:
- Lead with Pass, Fail, or Inconclusive, then report expected and observed outcomes, evidence, version, checks run or reused, and remaining gaps per criterion.

Boundary: Verify only. Keep project files read-only with no fixes or snapshot updates, clean up isolated temporary files, and use external services only with explicit authorization.
