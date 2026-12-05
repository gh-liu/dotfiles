---
name: testing
description: Design, run, and interpret tests and realistic entry-point checks to verify code or configuration behavior. Use when adding or updating tests, checking a fix against the original failure, or showing that a change preserves a contract, rather than when diagnosing an unknown failure cause, isolating a single factor's effect in an experiment, or building a verifier for candidate search.
metadata:
  kind: practice
---

# Testing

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
- Before editing poorly tested legacy code whose intended behavior is unclear—and when tests are in scope—add a characterization test pinning down current behavior.
- Verify invariants across states and versions: test writing new formats and reading legacy fixtures for persistence or protocol changes, using table-driven or property-based checks for round-trip, idempotence, or ordering invariants when appropriate.

## Keep tests readable, deterministic, and honest

- Focus each test on one behavior with descriptive, localized setup (DAMP) instead of opaque shared fixtures or conditionals, so a failure pinpoints the broken contract.
- Keep tests deterministic and isolated: avoid wall-clock sleeps, unawaited async races, order dependencies, shared mutable state, or live external services unless explicitly testing an integration.
- Run affected tests alongside applicable build, type, and lint checks, separating pre-existing failures from new regressions; re-run after the final edit and report observed outcomes.
- When a test fails, check both the assertion and behavior against the contract: fix a flawed test when in scope, but leave valid failing tests intact when production code breaks the contract—never weaken or delete assertions to force green.
- When missing credentials, dependencies, or environments block critical checks, state what is blocked, what executed checks cover, and which specific risk remains unverified.

## Examples

**Behavior and failure side effects over mocks.** To test an idempotent order handler when payment times out, inject a fake payment client at the gateway interface rather than asserting internal repository calls, and assert both the returned timeout error and that no order record was committed.

**State compatibility invariant.** After adding an optional `timezone` field to saved schedules, test both saving and loading a schedule with `timezone` set and loading a legacy fixture without `timezone` to confirm backward-compatible fallback.

**Configuration entry-point check.** After editing a routing or lint configuration file, run the tool's real validation or dry-run command against representative inputs instead of relying on syntax highlighting alone.

References: Gerard Meszaros, *xUnit Test Patterns*; Titus Winters, Tom Manshreck, and Hyrum Wright (eds.), *Software Engineering at Google* (Testing chapters); Vladimir Khorikov, *Unit Testing Principles, Practices, and Patterns*; Michael C. Feathers, *Working Effectively with Legacy Code*; Ding Yuan et al., *Simple Testing Can Prevent Most Critical Failures* (OSDI 2014); Qingzhou Luo et al., *An Empirical Analysis of Flaky Tests* (FSE 2014); Koen Claessen and John Hughes, *QuickCheck* (ICFP 2000).
