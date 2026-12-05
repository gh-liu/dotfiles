---
description: Review changes or current code and configuration for correctness, necessity, simpler alternatives, and test gaps
argument-hint: "[changes, git ref, or path]"
---

Review: ${@:-the latest code changes in the current session or current working tree}

Strategy:
- Use the latest effective requirement or contract in the current session as the review baseline. For a path or current-state target, inspect its contents even in a clean working tree. For changes, a commit, or a diff (including changes scoped to a path), inspect the selected diff. If that diff is empty, report that and stop.
- Check available verification results (build, typecheck, lint, tests) before treating the change as ready.
- Evaluate correctness, contract safety, necessity, and test adequacy against the baseline.

Output:
- Lead with the overall judgment (including any missing, failing, or stale checks), then list actionable findings by severity with location, a concrete scenario, and a fix.
- Note any existing docs or shared contracts that must be updated if the change or proposed fix alters an interface or invariant (omit if none).

Boundary: Read-only; do not modify files or run auto-fixers.

Continuation: If the user requested fixes as well as review, apply and verify findings with a clear, in-scope correction. Report the remaining findings without editing.
