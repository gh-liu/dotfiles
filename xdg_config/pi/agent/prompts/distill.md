---
description: Distill changes via isolated ablation, atomic partitioning, independent validation, and blind review without modifying the working tree
argument-hint: "[changes, git ref, or commit range]"
---

Distill: ${@:-the latest changes in the current session or current working tree}

Strategy:
- Anchor to the latest effective requirements, hard constraints, non-goals, and pre-change baseline in the current session; if the effective diff in scope is empty, report that and stop.
- Partition candidate changes into single-purpose atomic units by logical boundary (not file type) with explicit dependencies so each unit can be validated, merged, and reverted independently.
- Run ablation against the pre-change baseline in an isolated temporary worktree or copy (never mutating the original working tree) to identify unrelated refactors, over-engineering, duplicate logic, and changes lacking measurable acceptance value; test synergistic edits together so interaction effects are preserved.
- Validate each retained unit on its minimal dependency set—establishing what problem it solves, what breaks without it, whether a simpler alternative exists, and what reproducible evidence backs it—then run integrated verification on all retained units together.
- Run an independent blind review on each retained unit across correctness, necessity, simplicity, maintainability, regression risks, and test coverage, and clean up every temporary worktree or copy afterward.

Output:
- Lead with original scope, proposed atomic units with dependency and recommended merge order, and integrated verification results.
- For each retained unit, state its objective, necessity, observable benefit, verification evidence, and independent review findings.
- List candidate edits recommended for removal with ablation reasons, followed by unresolved risks, unverified claims, and uncertainties.

Boundary: Keep the original working tree read-only; run ablation checks only in isolated temporary copies or worktrees and remove them afterward; do not edit repository files, commit, or rewrite git history.

Continuation: Stop with the distillation proposal and report. Apply the agreed pruning, review fixes, or atomic splits only after explicit user confirmation.
