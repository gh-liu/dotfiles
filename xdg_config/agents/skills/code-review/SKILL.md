---
name: code-review
description: Review current code, configuration, design docs, plans, diffs, commits, or pull requests for correctness, contract safety, necessity, and test adequacy without modifying files. Use when auditing an implementation, specification, or proposed changes for defects or simpler alternatives, rather than when explaining how code works, diagnosing an unknown runtime failure, or writing tests.
metadata:
  kind: strategy
---

# Code review

Audit the requested target against its stated requirement, surrounding contracts, and available verification evidence to catch defects, unnecessary complexity, and regression risks before merge or acceptance. Skip exhaustive review of generated code or mechanical formatting changes once tool checks confirm they match configuration.

## Ground the review in actual state

- For current-state reviews, inspect the target as it exists. For a commit or explicit diff, stop if its diff is empty. For working-tree reviews, include staged, unstaged, and untracked files in scope before deciding there is nothing to review. Trace relevant callers, types, schemas, contracts, dependency manifests, and active project design docs before forming judgments.
- Check available build, typecheck, lint, and test results before treating a change as ready, noting missing, failing, or stale checks as review risks rather than assuming they passed.

## Evaluate correctness, necessity, and testability

- Verify behavior on happy paths, boundary conditions, failure paths, concurrency, and rollback or partial-failure states against the system's invariants and external contracts.
- Look for hidden coupling across modules, persisted formats, configuration keys, or implicit ordering assumptions that could break callers outside the diff.
- Flag implicit state machines (scattered booleans or mutually dependent optionals that permit illegal states), hand-mirrored types duplicating a library or schema definition, broad error swallowing that hides invariant violations, and user-facing errors or copy that leak internal implementation details.
- Apply a necessity check to every substantive change: ask what breaks if it is omitted or replaced with a simpler mechanism already in the codebase, standard library, or existing project dependencies; for stacked or dependent changes, verify each unit on its minimal dependency set before integrated review.
- Check whether tests exercise the changed observable contract and would actually fail if the defect or regression returned; flag shallow mocks or happy-path-only coverage.
- For designs, specs, or implementation plans, separate high-altitude review (root problem, reuse, YAGNI, alternatives) from execution readiness (falsifiable, implementation-independent acceptance criteria that reject plausible near-misses, zero unmade design decisions left to the implementer, and an explicit target file boundary).
- Paraphrase in 3–5 sentences what a non-trivial spec proposes and how the existing system works before listing defects—a wrong paraphrase exposes missing context or broken logic.
- Ignore style preferences already enforced by linters or formatters, but flag misleading names or abstractions that contradict actual invariants or behavior.

## Deliver high-signal findings

- Lead with the overall judgment—including any missing, failing, stale, or incomplete verification—so the author knows immediately whether the change is ready or blocked.
- Order actionable findings by severity (blocking defects and contract breaks first, then simplification opportunities and test gaps). Anchor each finding to `file:line`, state a concrete failure or maintenance scenario, and propose a minimal fix.
- Flag any existing documentation, runbooks, or shared contracts that must be updated if the change or proposed fix alters an interface or invariant.
- Escalate findings that rely on unwritten team conventions outside the codebase or document rather than contesting or dropping them silently.

## Examples

**Concrete failure scenario over vague concern.** Instead of *"This cache lookup might race"*, write: *"In `src/cache.ts:42`, concurrent misses for the same key both trigger `fetchOrigin` and overwrite the entry without coalescing, doubling upstream load during expiry spikes. Share an in-flight promise per key."*

**Necessity check.** When a diff adds a 40-line `StrategyRegistry` class with only two static implementations called in one switch site, flag that a direct map or branch removes the indirection without losing extensibility.

References: Karl E. Wiegers, *Peer Reviews in Software*; Google Engineering Practices, *How to do a code review*; John Ousterhout, *A Philosophy of Software Design*.
