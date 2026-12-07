---
description: Review changes, current code, configuration, or design plans for correctness, necessity, simpler alternatives, and test gaps
argument-hint: "[changes, git ref, or path]"
---

Review: ${@:-the latest code changes in the current session or current working tree}

Strategy:
- Use the latest effective requirement or contract in the current session as the review baseline. For a path or current-state target (including design docs or plans), inspect its contents even in a clean working tree. For changes, a commit, or a diff (including changes scoped to a path), inspect both tracked diffs and newly added untracked files in scope while excluding unrelated pre-existing edits; if the effective diff is empty, report that and stop.
- Check available verification results (build, typecheck, lint, tests) before treating the change as ready. If any required file or delegated review cannot complete, report incomplete coverage instead of treating it as clean.
- Evaluate correctness, contract safety, necessity, and test adequacy against the baseline. For design docs or plans, separate high-altitude fit (root problem, reuse, YAGNI) from execution readiness (zero unmade design decisions and an explicit target file boundary).

Output:
- Lead with the overall judgment (including any missing, failing, stale, or incomplete checks). For non-trivial design docs or plans, include a 3–5 sentence paraphrase of what the target proposes and how the existing system works before listing findings.
- List actionable findings by severity with location, a concrete scenario, and a fix.
- Note any existing docs or shared contracts that must be updated if the change or proposed fix alters an interface or invariant (omit if none).

Boundary: Read-only; do not modify files or run auto-fixers.

Continuation: If the user requested fixes as well as review, apply and verify findings with a clear, in-scope correction (contesting any independent finding only with checkable evidence, and stopping if new findings trigger churn on just-edited lines). Report the remaining findings without editing.
