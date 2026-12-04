---
name: testing
description: Design, run, and interpret tests and realistic entry-point checks to verify code or configuration behavior. Use when adding or updating tests, checking a fix against the original failure, or showing that a change preserves a contract, rather than when diagnosing an unknown failure cause or isolating a single factor's effect in an experiment.
metadata:
  kind: practice
---

# Testing

Design and run tests that catch real regressions while staying resilient to valid refactors. Scale testing depth to risk and blast radius: targeted tests and static checks suffice for local, low-risk edits, while contract, schema, or cross-component changes require realistic entry-point and compatibility checks.

## Choose the right layer and boundary

- Check whether existing tests already exercise the target success and failure paths through a realistic entry point, and run them before adding new ones.
- Test observable behavior through the entry point callers actually use rather than mirroring private helpers or internal call sequences.
- Prefer fast, deterministic integration or end-to-end tests over isolated unit tests when the existing setup supports them; narrow to unit tests for pure logic, dense edge-case matrices, or non-deterministic higher layers.
- Prefer real implementations or lightweight fakes at existing architectural seams over heavy mocks; when realistic testing lacks seams, run a direct, non-destructive entry-point check (such as a CLI command or dry-run) when feasible and report the testability gap.
- For configuration or schema changes, validate through the actual loader, parser, validator, or dry-run command rather than inspecting the file by eye alone.

## Test contracts, edge cases, and failure paths

- Assert observable outcomes—return values, state transitions, persisted records, or externally visible effects—across normal, boundary, and error paths. Explicitly test error handlers, fault-triggered multi-event orderings, and that failure paths leave no unintended side effects.
- For a reproducible bug, run the regression test before and after the fix (or against the unpatched behavior) to confirm it fails on the defect and passes with the fix; when direct reproduction is infeasible, test as close to the trigger as possible.
- When changing poorly tested or legacy code whose intended behavior is unclear—and the task allows editing tests—write a characterization test that pins down current behavior before editing.
- Check invariants that span states, versions, or broad input domains: verify both writing new data and reading legacy formats for persistence or protocol changes, and use table-driven or property-based checks for round-trip, idempotence, or ordering invariants when appropriate.

## Keep tests readable, deterministic, and honest

- Focus each test on one behavior with descriptive, localized setup (DAMP) rather than opaque shared fixtures or conditional logic in tests, so a failure immediately pinpoints the broken contract.
- Keep automated tests deterministic and isolated: avoid wall-clock sleeps, unawaited async races, test-order dependencies, shared mutable state, or live external services unless explicitly verifying an integration.
- Run affected tests alongside applicable type, build, and lint checks, separating pre-existing failures from new regressions; re-run after the final edit and report observed command outcomes.
- When a test fails, compare both its assertion and the observed behavior against the contract: fix a flawed test when the task allows editing tests, but if production code violates the contract, keep the failing test as evidence and never weaken or delete assertions.
- When missing credentials, dependencies, or environments block critical testing, state what is blocked, what executed checks cover, and what specific risk remains unverified.

## Examples

**Behavior and failure side effects over mocks.** To test an idempotent order handler when payment times out, inject a fake payment client at the gateway interface rather than asserting internal repository calls, and assert both the returned timeout error and that no order record was committed.

**State compatibility invariant.** After adding an optional `timezone` field to saved schedules, test both saving and loading a schedule with `timezone` set and loading a legacy fixture without `timezone` to confirm backward-compatible fallback.

**Configuration entry-point check.** After editing a routing or lint configuration file, run the tool's real validation or dry-run command against representative inputs instead of relying on syntax highlighting alone.

References: Gerard Meszaros, *xUnit Test Patterns*; Titus Winters, Tom Manshreck, and Hyrum Wright (eds.), *Software Engineering at Google* (Testing chapters); Vladimir Khorikov, *Unit Testing Principles, Practices, and Patterns*; Michael C. Feathers, *Working Effectively with Legacy Code*; Ding Yuan et al., *Simple Testing Can Prevent Most Critical Failures* (OSDI 2014); Qingzhou Luo et al., *An Empirical Analysis of Flaky Tests* (FSE 2014); Koen Claessen and John Hughes, *QuickCheck* (ICFP 2000).
