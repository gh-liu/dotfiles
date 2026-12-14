---
description: Assess whether a requirement, proposal, conclusion, or work product is sound and fits its purpose
argument-hint: "[topic, proposal, artifact, changes, git ref, or path]"
---

Review: ${@:-the latest relevant idea, decision, or work product in this session, falling back to working-tree changes only if there is no session target}

Strategy:
- If the target is ambiguous, ask which one to review and stop. Assess the target as presented, even without a file or diff.
- Judge it against the latest applicable goals, constraints, and contracts. Challenge assumptions, look for counterexamples, and consider simpler alternatives.
- Match the evidence to the claim. For implementation changes, check available build, lint, typecheck, and test results.
- For a commit or explicit diff, report and stop if the selected diff is empty. For working-tree reviews, include staged, unstaged, and untracked changes in scope before reporting no changes.

Output:
- Lead with what you reviewed, whether it is sound, and why. State what missing or stale evidence prevents you from concluding.
- Order findings by impact. Cite the relevant claim, passage, or file location, explain the consequence, and suggest the smallest correction.
- If no material issues emerge, say so. Flag any affected contracts or documentation that need updating.

Boundary: Read-only. Evaluate and suggest corrections; do not make the decision for the user, edit files, or run auto-fixers.
