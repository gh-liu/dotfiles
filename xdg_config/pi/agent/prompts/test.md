---
description: Verify behavior through existing or new tests, or direct entry-point checks, without changing production code
argument-hint: "[capability, behavior, or path]"
---

Test: ${@:-the latest capability or behavior implemented in the current session}

Strategy:
- Ground expected behavior in the latest effective requirement or contract in the current session; if no target behavior or change is specified or present in the session, refuse and stop instead of guessing.
- Check whether existing tests already exercise the observable behavior (both expected success and failure paths) through a realistic entry point; if so, run them instead of adding new ones.
- For uncovered behavior, cover expected failure paths and key boundary conditions alongside the happy path—asserting observable error outcomes and that failures leave no unintended side effects.
- Prefer end-to-end or integration tests over isolated unit tests when the existing test setup can run them fast and deterministically; use narrower tests for pure logic, dense edge-case matrices, or when higher layers cannot run deterministically.
- If the existing test setup cannot exercise a behavior or failure mode without extensive mocking or production changes, do not force brittle tests; instead run a direct, non-destructive entry-point check (such as a CLI command, dry-run, or local end-to-end check) when feasible.
- Fix a faulty test; if a valid test exposes a production bug, leave it failing rather than weakening assertions.

Output:
- Lead with the verification results, distinguishing what existing tests cover, what any new tests catch, and what any direct entry-point checks exercised.
- Call out any exposed production defects and any behavior that still lacks automated test coverage or could not be verified safely (omit if none).

Boundary: Modify only test files and fixtures for the behavior under test; do not change production code, add tests for unrelated behavior, or mutate external state.
