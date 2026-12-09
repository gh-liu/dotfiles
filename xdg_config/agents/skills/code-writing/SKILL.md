---
name: code-writing
description: Structure non-trivial code changes, module boundaries, and behavior-preserving refactors. Use when decomposing modules, changing shared interfaces, or refactoring existing code, rather than for routine local edits, clarifying ambiguous goals, reading unfamiliar code, diagnosing an unknown root cause, or writing tests alone.
metadata:
  kind: strategy
---

# Code writing

Structure non-trivial code changes around stable module boundaries, behavior-preserving refactor steps, and self-enforcing interfaces. Skip this skill for routine, localized edits where the existing structure already fits.

## Decompose around change, not steps

- Inspect surrounding callers, dependency manifests, data ownership, and error conventions before reshaping code so new boundaries fit existing seams and reuse standard-library or existing-dependency capabilities without adding packages.
- Decompose modules around design decisions likely to change (data representations, wire or storage formats, external policies) rather than sequential execution steps, favoring deep modules with narrow interfaces over shallow pass-through wrappers.
- Extract a helper or module only when it reduces caller cognitive load, shares non-trivial logic, or owns a distinct invariant; inline single-use forwarding wrappers and split large files only when they mix unrelated change axes, not to hit a line limit.

## Make states and interfaces self-enforcing

- Replace scattered boolean flags and mutually dependent optional fields with explicit tagged states or sum types so illegal state combinations cannot be constructed.
- Derive or reuse types directly from libraries and source schemas instead of mirroring parallel definitions that drift out of sync.
- Define harmless edge cases out of existence where domain semantics allow, rather than forcing boilerplate error handling onto callers.
- Reserve comments for non-obvious rationale, trade-offs, and invariants that types and code cannot express; never restate what the implementation already says.

## Separate refactoring from behavior changes

- Complete preparatory structural tidying as strictly behavior-preserving steps before changing behavior so regressions stay easy to isolate.
- Sequence shared-interface migrations additively (expand, migrate callers and tests, then remove the old form) instead of a flag day.

## Examples

**Deep module over pass-through wrappers.** Instead of splitting one flow into `OrderValidator`, `OrderNormalizer`, and `OrderPersister` classes that forward payloads step by step, hide those details behind one `OrderStore.save(rawOrder)` boundary with a narrow interface.

**Explicit states over boolean flags.** Instead of tracking `{ isLoading, isError, data, error }` where `isLoading` and `isError` can both be true, model a tagged state—`idle`, `loading`, `ready(data)`, or `failed(error)`—so every state carries only its valid payload.

**Define errors out of existence.** Instead of making `unset(key)` throw `KeyNotFoundError` and forcing every cleanup caller to catch it, define `unset(key)` as ensuring `key` is absent so missing keys succeed as a no-op.

**Separate tidying from feature work.** When adding retry budgets requires extracting a transport helper from a long client method, extract the helper without altering behavior first, verify existing checks pass, then add the retry policy in the next step.

References: John Ousterhout, *A Philosophy of Software Design*; Kent Beck, *Tidy First?*; David L. Parnas, *On the Criteria To Be Used in Decomposing Systems into Modules* (CACM 1972); Yaron Minsky, *Effective ML*.
