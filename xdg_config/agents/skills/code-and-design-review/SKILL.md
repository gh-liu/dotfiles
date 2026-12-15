---
name: code-and-design-review
description: Review code and design artifacts without changing them. Use when auditing a spec, implementation plan, configuration, diff, commit, or PR for defects, unnecessary complexity, and test gaps, and reporting evidence-backed findings by severity.
metadata:
  kind: strategy
---

# Code and design review

Review a proposed design or implementation against its requirements, contracts, and verification evidence. Report concrete defects, unnecessary complexity, risks, and test gaps without editing the artifact. Skip exhaustive review of generated code or mechanical formatting once tool checks confirm it matches the configuration.

## Establish the review scope

- Review the requested artifact as it stands, even without a diff. Identify the requirements, contracts, and active design decisions that constrain it.
- For each proposed change, ask what would break if it were omitted or replaced with a simpler alternative from the codebase, standard library, or existing dependencies.

## Review proposals, specs, and implementation plans

- For a proposal, test whether the problem is real and the assumptions hold. State your interpretation only if it affects a finding. Do not require file-level details from an early proposal.
- For a spec, check whether observable criteria reject plausible near-misses.
- For an implementation plan, also check change boundaries, unresolved design decisions, and how each step will be verified.

## Review implementations and changes

- For an explicit diff, stop if it is empty. For working-tree reviews, check staged, unstaged, and untracked files in scope before reporting no changes.
- Trace relevant callers, types, schemas, and dependency manifests before judging impact.
- Check whether each change sits in the layer that owns its invariant or contract; flag logic patched onto a caller, transport, or UI boundary instead of the owning module.
- Check available build, typecheck, lint, and test results before treating a change as ready. Flag missing, failing, or stale checks.
- Verify behavior on happy paths, boundary conditions, failure paths, concurrency, and rollback or partial-failure states against the system's invariants and external contracts.
- Look for hidden coupling across modules, persisted formats, configuration keys, or implicit ordering assumptions that could break callers outside the diff.
- Flag implicit state machines (scattered booleans or mutually dependent optionals that permit illegal states), hand-mirrored types duplicating a library or schema definition, broad error swallowing that hides invariant violations, and user-facing errors or copy that leak internal implementation details.
- For stacked or dependent changes, verify each unit on its minimal dependency set before integrated review.
- Check whether tests exercise the changed observable contract and would actually fail if the defect or regression returned; flag shallow mocks or happy-path-only coverage.
- Ignore style preferences already enforced by linters or formatters, but flag misleading names or abstractions that contradict actual invariants or behavior.

## Report actionable findings by severity

- Lead with the overall judgment—including any missing, failing, stale, or incomplete verification—so the author knows immediately whether the change is ready or blocked.
- For multi-file or cross-layer diffs, orient the reader with a brief layer or data-flow map that attaches key diff hunks (`file:line`) and related findings to the boundary they touch; skip the map for localized single-file edits.
- Order actionable findings by severity (blocking defects and contract breaks first, then simplification opportunities and test gaps). Anchor each finding to `file:line` or, for a discussion, the specific claim. Describe a concrete consequence and propose a minimal fix.
- Flag any existing documentation, runbooks, or shared contracts that must be updated if the change or proposed fix alters an interface or invariant.
- Escalate findings that rely on unwritten team conventions outside the codebase or document rather than contesting or dropping them silently.

## Examples

**Concrete failure scenario over vague concern.** Instead of *"This cache lookup might race"*, write: *"In `src/cache.ts:42`, concurrent misses for the same key both trigger `fetchOrigin` and overwrite the entry without coalescing, doubling upstream load during expiry spikes. Share an in-flight promise per key."*

**Necessity check.** When a diff adds a 40-line `StrategyRegistry` class with only two static implementations called in one switch site, flag that a direct map or branch removes the indirection without losing extensibility.

**Layer-anchored diff walkthrough.** For a checkout change touching API, service, and repository files, outline the flow (`HTTP handler -> CheckoutService -> OrderRepo`), attach each file's key diff (`file:line`) and findings under its layer so misplaced validation in the handler stands out immediately, then list actionable findings by severity.

References: Karl E. Wiegers, *Peer Reviews in Software*; Google Engineering Practices, *How to do a code review*; John Ousterhout, *A Philosophy of Software Design*.
