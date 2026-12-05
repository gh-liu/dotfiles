---
description: Report requirements, constraints, implementation, verification, and persisted artifacts for acceptance
argument-hint: "[task, changes, or deliverable]"
---

Report acceptance status for: ${@:-the latest completed work or task changes in the current session}

Strategy:
- Anchor to the latest effective requirements, hard constraints, and non-goals in the current session; if no completed work, relevant changes, or concrete target exist, report that and stop instead of fabricating a brief.
- Ground all claims in actual files on disk, relevant commits or working-tree diffs for this task (excluding unrelated workspace changes), and recorded verification output rather than memory.
- Cross-check each requirement and hard constraint against both the implementation and recorded verification; flag verification output as stale if files under test changed after it was run.

Output:
- Lead with an acceptance readiness summary stating whether requirements and constraints are satisfied, flagging any gaps, verification issues, or residual risks.
- Requirements, hard constraints, non-goals, and invariants that had to hold.
- Implementation summary: key changes and design choices grounded in the task's actual changed or added files.
- Testing and verification results: what ran, how it exercised the behavior, observed pass/fail outcomes, and any stale, missing, or unverified paths.
- Persisted artifacts for future use: exact on-disk paths, what each provides or how to reuse it, and persistence state (committed, uncommitted, or temporary/untracked); explicitly note if nothing reusable was persisted beyond code changes or if key conclusions remain session-only.

Boundary: Read-only; do not modify files, run verification commands (tests, builds, or linters), or sign off on acceptance for the user.

Continuation: Stop after reporting acceptance status unless the user requested a specific follow-up. Report stale checks as gaps; do not rerun them as part of reporting.
