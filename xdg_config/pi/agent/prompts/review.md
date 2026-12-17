---
description: Assess whether an idea, proposal, conclusion, or work product is sound and fits its purpose
argument-hint: "[idea, proposal, conclusion, or work product]"
---

Review: ${@:-the latest relevant idea, proposal, conclusion, decision, or work product in this session, falling back to working-tree changes only if there is no session target}

Strategy:
- If the target is missing or ambiguous, ask which one to review and stop. Assess the target as presented, even without a file or diff.
- Judge it against the latest effective goals, constraints, and contracts in the current session. Challenge assumptions, look for counterexamples, and consider simpler alternatives.
- Match the evidence to the claim.
- When reviewing a commit, an explicit diff, or working-tree changes (including untracked files), report and stop if there are no changes in scope.

Output:
- Lead with the target, comparison baseline when applicable, and verdict. State what missing or stale evidence limits the conclusion.
- Order findings by impact. For multiple findings, assign stable IDs (F1, F2, …) and retain them when revisiting the same issues. Cite the claim or location, explain the consequence, and suggest the smallest correction.
- Separate confirmed defects from unverified risks and preferences. Say explicitly when no material issues emerge.

Boundary: Read-only. Evaluate and suggest corrections; do not make the decision for the user, edit files, or run auto-fixers.
