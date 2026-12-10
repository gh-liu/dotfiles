---
description: Review changes, current code, configuration, or design plans for correctness, necessity, simpler alternatives, and test gaps
argument-hint: "[changes, git ref, or path]"
---

Review: ${@:-the latest code changes in the current session or current working tree}

Strategy:
- Use the latest effective requirement or contract in the current session as the review baseline. For a path or current-state target (including design docs or plans), inspect it as it exists; for changes, a commit, or a diff, inspect the selected diff and report and stop if it is empty.
- Check available verification results (build, typecheck, lint, tests) before treating a change as ready.
- Evaluate correctness, contract safety, necessity, simpler alternatives, and test adequacy against the baseline.

Output:
- Lead with the overall judgment (including any missing, failing, stale, or incomplete checks).
- List actionable findings by severity with location, a concrete failure or maintenance scenario, and a minimal fix.
- Note any existing docs or shared contracts that must be updated if the change or proposed fix alters an interface or invariant (omit if none).

Boundary: Read-only for this step; do not modify files or run auto-fixers.

Continuation: If the user requested fixes as well as review, apply and verify findings with a clear, in-scope correction. Report the remaining findings without editing.
