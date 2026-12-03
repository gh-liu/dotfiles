---
description: Review changes for correctness, necessity, simpler alternatives, and test gaps
argument-hint: "[changes, git ref, or path]"
---

Review: ${@:-the latest code changes in the current session or current working tree}

Strategy:
- Inspect the actual diff and changed files first against the latest effective requirement or contract in the current session; if there are no changes to review, report that and stop.
- Inspect available verification results (build, typecheck, lint, tests) to judge whether the change has been checked before treating it as ready.
- Reason from first principles: identify the underlying contract, invariants, and constraints before accepting assumptions or implementation details.
- Check correctness, contract and edge-case safety, hidden coupling, and whether tests would catch regressions.
- Question necessity: for each substantive change, ask what breaks if it is removed or replaced with a simpler mechanism.

Output:
- Lead with the overall judgment (including any missing or failing checks), then list actionable findings by severity with location, a concrete scenario, and a fix.
- Note any existing docs or shared contracts that must be updated if the change or proposed fix alters an interface or invariant (omit if none).

Boundary: Read-only; do not modify files or run auto-fixers.
