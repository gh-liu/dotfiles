---
description: Review changes for correctness, necessity, simpler alternatives, and test gaps
argument-hint: "[changes, git ref, or path]"
---

Review: ${@:-the latest code changes in the current session or current working tree}

Strategy:
- Inspect the actual diff and changed files first against the latest effective requirement or contract in the current session; if there are no changes to review, report that and stop.
- Check available verification results (build, typecheck, lint, tests) before treating the change as ready.
- Evaluate correctness, contract and edge-case safety, hidden coupling, necessity/simpler alternatives, and whether tests would catch regressions.

Output:
- Lead with the overall judgment (including any missing, failing, or stale checks), then list actionable findings by severity with location, a concrete scenario, and a fix.
- Note any existing docs or shared contracts that must be updated if the change or proposed fix alters an interface or invariant (omit if none).

Boundary: Read-only; do not modify files or run auto-fixers.
