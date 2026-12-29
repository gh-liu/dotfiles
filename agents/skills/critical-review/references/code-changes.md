# Reviewing code and configuration changes

Focused checks for non-trivial code, commit, PR, and configuration reviews in [critical review](../SKILL.md). Skip exhaustive review of generated code or mechanical formatting once tooling confirms conformance.

## Scope and orientation

- Trace relevant callers, types, schemas, and dependency manifests before judging impact. Compare the same execution path before and after the change.
- For multi-file or cross-layer diffs, orient the reader with a brief layer or data-flow map attaching key diff hunks (`file:line`) and findings to the boundary they touch; omit the map for localized edits.
- For stacked or dependent changes, verify each unit on its minimal dependency set before integrated review.

## High-leverage defect checks

- **Attribution**: Separate defects introduced, exposed, or worsened by the diff from unrelated pre-existing issues, and flag uncertain attribution.
- **Configuration**: Trace how consumers load defaults and overrides, which value takes effect in the target environment, and whether existing users see a behavior change.
- **Invariant ownership**: Flag logic patched onto a caller, transport, or UI boundary instead of the layer that owns the invariant or contract.
- **State, concurrency, and failure paths**: Check boundary conditions, rollback states, cross-mechanism interactions (for example, replication with GC), shotgun parsing interleaved with irreversible side effects, scattered booleans allowing illegal states, and catch-all branches swallowing invalid transitions.
- **Compatibility and coupling**: Look for hidden coupling across modules, persisted formats, config keys, or undocumented observable behavior callers may rely on (Hyrum's Law), plus hand-mirrored types drifting from their schema.
- **Error and security hygiene**: Flag broad error swallowing and user-facing errors leaking internal details or credentials.
- **Verification quality**: Check available build, typecheck, lint, and test results before treating a change as ready; flag missing, failing, stale, shallow-mock, or happy-path-only checks.
- **Docs and conventions**: Flag affected documentation or shared contracts that must update with interface or invariant changes. Ignore style preferences enforced by linters, but flag misleading names or abstractions that contradict invariants. Escalate unwritten team conventions rather than contesting or dropping them silently.

## Example

**Concrete failure scenario over vague concern.** Instead of *"This cache lookup might race"*, write: *"In `src/cache.ts:42`, concurrent misses for the same key both trigger `fetchOrigin` and overwrite the entry without coalescing, doubling upstream load during expiry spikes. Share an in-flight promise per key."*
