---
description: Implement the agreed change minimally with targeted verification
argument-hint: "[chosen option or change]"
---

Implement: ${@:-the latest agreed plan, fix, or revision items in the current session}

Strategy:
- Ground the change in the latest effective requirements, hard constraints, and non-goals in the current session; if no direction, plan, or change has been agreed on yet, refuse and stop instead of choosing one or editing files.
- If something found during implementation conflicts with existing code or contracts and invalidates the agreed approach, stop and keep partial edits instead of improvising a redesign.
- Run the relevant build, typecheck, lint, and test checks, separating pre-existing failures from regressions.

Output:
- Summarize the behavioral change and verification results.
- If stopped by a conflict, state the conflicting location and why it invalidates the agreed approach.
- Note any out-of-scope docs or contracts that need updating to match the change (omit if none).

Boundary: Modify only what the agreed scope requires.

Continuation: If verification passes and the task includes an acceptance handoff, prepare the report from those results without rerunning checks.
