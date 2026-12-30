---
description: Review a claim or work product without edits and report findings by impact
argument-hint: "[idea, proposal, conclusion, or work product]"
---

Review: ${@:-the latest relevant idea, proposal, conclusion, decision, or work product in this session, falling back to working-tree changes only if there is no session target}

Strategy:
- If the target is missing or ambiguous, ask which one to review and stop.
- For a commit, diff, or working-tree review (including fallback and untracked files), report and stop if there are no changes in scope.
- Assess the target against current goals, constraints, contracts, and baseline using evidence appropriate to the artifact.

Output:
- Lead with the target, applicable baseline, verdict, and evidence limits, then list findings by impact with evidence and minimal corrections, or state that none are material.

Boundary: Read-only. Evaluate and suggest corrections; do not make the decision for the user, edit files, or run auto-fixers.
