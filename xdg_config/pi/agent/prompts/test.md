---
description: Verify behavior through existing or new tests, or direct entry-point checks, without changing production code
argument-hint: "[capability, behavior, or path]"
---

Test: ${@:-the latest capability or behavior implemented in the current session}

Strategy:
- Ground expected behavior in the latest effective requirement or contract in the current session; if no target behavior or change is specified or present in the session, refuse and stop instead of guessing.
- Run existing tests first if they already exercise the target success and failure paths; add targeted tests only for uncovered behavior.
- When existing test seams cannot cover a behavior without changing production code, run a direct, non-destructive entry-point check instead.
- Fix faulty tests, but leave any valid test failing when it exposes a production defect.

Output:
- Lead with the verification results, distinguishing existing test coverage, new tests, and direct entry-point checks.
- Call out any exposed production defects and any behavior still lacking automated coverage or safe verification (omit if none).

Boundary: Modify only test files and fixtures for the behavior under test; do not change production code, add tests for unrelated behavior, or mutate external state.

Continuation: If a valid test fails and the task includes diagnosis, investigate the failure without editing production code. Otherwise, report the failing case.
