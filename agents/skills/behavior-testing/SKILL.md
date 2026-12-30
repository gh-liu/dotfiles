---
name: behavior-testing
description: Design and run deterministic tests of software behavior. Use when choosing a test layer, isolating legacy dependencies behind seams, exercising regressions and failure paths through real entry points, or checking compatibility. Skip formal Pass/Fail/Inconclusive sign-off.
metadata:
  kind: strategy
---

# Behavior testing

Design and run deterministic tests that protect observable contracts while allowing internal refactoring. For a local edit, targeted tests and static checks may suffice; for changes to protocols, schemas, or multiple components, verify behavior and compatibility through realistic entry points. Leave formal Pass/Fail/Inconclusive sign-off across an overall requirement set to dedicated verification.

## Choose the test layer and entry point

- Run existing checks that exercise the target behavior. Add cases only for gaps in the contract they cover.
- Choose the unit under test by the behavior its callers rely on. Exercise that contract through its public entry point rather than mirroring private helpers or internal call sequences, allowing internal collaborators and implementation details to change.
- Prefer the narrowest fast, deterministic test that exercises the intended contract. Expand to integration or end-to-end tests when the claim depends on component interactions or the full entry point; narrow to unit tests for pure logic, dense edge-case matrices, or non-deterministic higher layers.
- Prefer real implementations or lightweight fakes at narrow seams. If the claim depends on a component guarantee such as transaction isolation, exercise that guarantee on the real component when authorized, and state what a fake leaves unverified.
- If there is no seam, run a non-destructive entry-point check such as a CLI dry run and note the testability gap. Validate configuration or schema edits through the real loader, parser, validator, or dry-run command rather than eye inspection alone.

## Exercise contracts and failure paths

- Assert observable outcomes (return values, state transitions, persisted records, external effects) across normal, boundary, and error paths. Verify that error handlers and fault orderings leave no unintended side effects.
- For a reproducible defect, run the same regression case against the original and corrected behavior to confirm the test exposes the defect. For new behavior, prefer a test that fails for the expected reason before implementation, and include the passing test with the change.
- Use coverage to find unexercised paths, but do not treat high coverage as proof that boundary cases and outcomes are correct.
- For new critical invariants, verify that the test fails for the expected reason against an unpatched baseline or an isolated copy with the guard inverted; report unverified sensitivity when neither check is in scope.
- When working with poorly tested legacy code or complex external dependencies, follow [legacy seams](references/legacy-seams.md) for effect sketches, pinch-point seams, and characterization tests.
- For persistence or protocol changes, test both writing new formats and reading legacy fixtures. Use table-driven or property-based checks for round-trip, idempotence, and ordering invariants.

## Keep tests deterministic

- Focus each test on one behavior with descriptive, localized setup (DAMP) instead of opaque shared fixtures or conditionals, so a failure pinpoints the broken contract. Give parameterized cases descriptive names and make failures show expected vs. actual differences.
- Keep tests deterministic and isolated: inject clocks or pure state/I/O seams to exercise timeouts and retries without wall-clock sleeps, unawaited async races, shared mutable state, or live external accounts.
- Run CLI, plugin, or config checks with an isolated temporary `HOME` and XDG directory. Strip credentials and network access when testing untrusted code.

## Compare regression results

- Re-run affected tests and static checks after the final edit. For noisy suites, retain the full log until each failure is accounted for, and report failing cases with diagnostics and reproduction commands.
- Account for failed or timed-out runs alongside latency or pass metrics rather than dropping them from comparisons. For noisy or stochastic comparisons, do not treat a non-significant difference as proof of no effect without checking sample size or power, and label post-hoc input slices exploratory.
- Confirm any claimed pre-existing failure by re-running it against the clean baseline under the same conditions. When missing credentials, live accounts, or environments block a check, name the exact unverified risk.
- Never weaken assertions to force a pass. Fix faulty checks or broken implementations within scope and rerun the same case.

## Examples

**Payment timeout.** Have a fake provider charge once but lose the response. Allow the order to stay pending until reconciliation. Retry with the same key, reconcile, and assert exactly one charge and one paid order. Separately simulate a definitive refusal and check that the order stays unpaid.

**State compatibility invariant.** After adding an optional `timezone` field to saved schedules, test both saving and loading a schedule with `timezone` set and loading a legacy fixture without `timezone` to confirm backward-compatible fallback.

References: Michael C. Feathers, *Working Effectively with Legacy Code*; Gerard Meszaros, *xUnit Test Patterns*; Vladimir Khorikov, *Unit Testing Principles, Practices, and Patterns*; Ding Yuan et al., *Simple Testing Can Prevent Most Critical Failures*; Titus Winters et al., *Software Engineering at Google*; Dave Cheney, *Testing; how, what, why*.
