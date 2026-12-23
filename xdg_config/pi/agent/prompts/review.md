---
description: Review a claim or work product without edits and report findings by impact
argument-hint: "[idea, proposal, conclusion, or work product]"
---

Review: ${@:-the latest relevant idea, proposal, conclusion, decision, or work product in this session, falling back to working-tree changes only if there is no session target}

Strategy:
- If the target is missing or ambiguous, ask which one to review and stop. Assess the target as presented, even without a file or diff. For a commit, explicit diff or working tree, report and stop if there are no changes in scope. Include untracked files in working-tree reviews.
- Use the latest effective goals, constraints and contracts. Challenge assumptions, look for counterexamples and consider simpler alternatives. For changes, check whether the baseline already exhibits the behavior.
- Match evidence to the claim. For behavior, trace a reachable trigger to the consequence. For an argument, identify the premise or inference at issue. Try to disprove each finding against caller guarantees, counterexamples or tests. Drop refuted findings. Check whether cited tests can detect the claimed failure.

Output:
- Lead with the target, applicable baseline and verdict. State what context the reviewer shared with the author when independence matters. Name missing or stale evidence that limits the conclusion.
- Order findings by impact. For multiple findings, assign stable IDs (F1, F2, …) and retain them on follow-up. Cite the claim or location, explain the evidence and consequence, and suggest the smallest correction.
- Distinguish confirmed defects, unverified risks and optional preferences. Say explicitly when no material issues emerge.

Boundary: Read-only. Evaluate and suggest corrections; do not make the decision for the user, edit files, or run auto-fixers.
