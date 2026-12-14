---
name: behavior-testing
description: Design, run, and interpret tests and realistic entry-point checks to verify code or configuration behavior. Use when adding or updating tests, checking a fix against the original failure, or showing that a change preserves a contract, rather than when diagnosing an unknown failure cause, isolating a single factor's effect in an experiment, or building a verifier for candidate search.
metadata:
  kind: practice
---

# Behavior testing

Design and run tests that catch real regressions while staying resilient to valid refactors. Scale depth to blast radius: targeted tests and static checks fit local low-risk edits, whereas contract, schema, or cross-component changes need realistic entry-point and compatibility checks.

## Choose the right layer and boundary

- Run existing tests first if they already exercise the target success and failure paths through a realistic entry point before adding new ones.
- Test observable behavior through the caller's entry point rather than mirroring private helpers or internal call sequences.
- Prefer fast, deterministic integration or end-to-end tests when supported; narrow to unit tests for pure logic, dense edge-case matrices, or non-deterministic higher layers.
- Prefer real implementations or lightweight fakes at architectural seams over heavy mocks; when seams are missing, run a direct, non-destructive entry-point check (such as a CLI command or dry-run) and note the testability gap.
- Validate configuration or schema edits through the real loader, parser, validator, or dry-run command rather than eye inspection alone.

## Test contracts, edge cases, and failure paths

- Assert observable outcomes—return values, state transitions, persisted records, or external effects—across normal, boundary, and error paths, verifying that error handlers and fault orderings leave no unintended side effects.
- For a reproducible bug, run the regression test before and after the fix (or against unpatched behavior) to confirm it fails on the defect and passes with the fix.
- For new critical invariants, check that the test fails for the expected reason against an unpatched baseline or, when production edits are authorized, an isolated copy with the guard disabled or inverted. If neither check is in scope, report the unverified sensitivity.
- Before editing poorly tested legacy code whose intended behavior is unclear—and when tests are in scope—add a characterization test pinning down current behavior.
- Verify invariants across states and versions: test writing new formats and reading legacy fixtures for persistence or protocol changes, using table-driven or property-based checks for round-trip, idempotence, or ordering invariants when appropriate.

## Keep tests readable, deterministic, and honest

- Focus each test on one behavior with descriptive, localized setup (DAMP) instead of opaque shared fixtures or conditionals, so a failure pinpoints the broken contract.
- Keep tests deterministic and isolated: avoid wall-clock sleeps, unawaited async races, order dependencies, shared mutable state, or live external services and real user accounts unless explicitly testing an integration. Run CLI, plugin, or config checks with an isolated temporary `HOME`/XDG directory and stripped credentials or network access when verifying untrusted code.
- Re-run affected tests and static checks after the final edit, keeping full failure output until every failing test is named (never truncate failing logs through `tail`).
- Confirm any claimed pre-existing failure by re-running it against the clean baseline under the same conditions; when missing credentials, live accounts, or environments block a check, name the exact unverified risk.
- When a test fails, fix a flawed test when in scope, but leave valid failing tests intact when production code breaks the contract—never weaken or delete assertions to force green.

## Examples

**Behavior and failure side effects over mocks.** To test an idempotent order handler when payment times out, inject a fake payment client at the gateway interface rather than asserting internal repository calls, and assert both the returned timeout error and that no order record was committed.

**State compatibility invariant.** After adding an optional `timezone` field to saved schedules, test both saving and loading a schedule with `timezone` set and loading a legacy fixture without `timezone` to confirm backward-compatible fallback.

**Configuration entry-point check.** After editing a routing or lint configuration file, run the tool's real validation or dry-run command against representative inputs instead of relying on syntax highlighting alone.

References: Gerard Meszaros, *xUnit Test Patterns*; Vladimir Khorikov, *Unit Testing Principles, Practices, and Patterns*; Ding Yuan et al., *Simple Testing Can Prevent Most Critical Failures* (OSDI 2014).
