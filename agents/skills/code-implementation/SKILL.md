---
name: code-implementation
description: Structure non-trivial code changes and refactors. Use when improving readability at call sites, decomposing modules around change, enforcing state and boundary invariants, or migrating shared interfaces in stages.
metadata:
  kind: strategy
---

# Code implementation

Structure non-trivial code changes around stable module boundaries, behavior-preserving refactor steps, and self-enforcing interfaces and invariants. For a readability refactor, start where the reader loses the thread. Skip trivial local edits that introduce no new state, concurrency, or boundary risk.

## Decompose around change, not steps

- Inspect surrounding callers, dependency manifests, data ownership, and error conventions before reshaping code so new boundaries fit existing seams and reuse standard-library or existing dependencies without adding packages.
- Trace the call chain, data flow, and parallel implementations to find the layer that owns each decision's state or contract. Align on ownership before editing when layers conflict.
- Weigh the propagation cost of codebase-wide invariants before adopting them: a strong invariant should simplify the common workload rather than forcing every caller to pay for a rare edge case.
- Decompose modules around design decisions likely to change (data representations, wire or storage formats, external policies) rather than sequential execution steps, favoring deep modules with narrow interfaces over shallow pass-through wrappers.
- Extract a helper or module only when it reduces caller cognitive load, shares non-trivial logic, or owns a distinct invariant; inline single-use forwarding wrappers and split large files only when they mix unrelated change axes, not to hit a line limit.
- Keep the main flow at one level of abstraction: call whole actions such as `save(order)` rather than spelling out `validate`, `normalize`, and `persist` in the caller unless the caller owns that sequence and reacts to each step.

## Make states and interfaces self-enforcing

- Derive or reuse types directly from libraries and source schemas instead of mirroring parallel definitions that drift out of sync.
- Replace scattered boolean flags and mutually dependent optional fields with explicit tagged states or sum types so illegal state combinations cannot be constructed.
- Distinguish facts that hold for a local value from facts that can change across an `await`, I/O call, or concurrent write; enforce uniqueness and state transitions at the shared write boundary.
- Define harmless edge cases out of existence where domain semantics allow, rather than forcing boilerplate error handling onto callers.
- When implementing stateful protocols, finite lifecycles, concurrent fan-out, non-trivial loops/cursors, or untrusted input/auth boundaries, follow [invariants](references/invariants.md).

## Make intent visible at the point of use

- Read each call site without opening the implementation. If the reader must look up a flag, unit, or side effect, use a named argument, an explicit unit, or a verb that names the effect.
- Name a compound condition after the decision it represents, keep simple comparisons inline, and preserve short-circuit evaluation when extracting predicates.
- Use guard clauses for cases that end the operation, keep symmetric outcomes together, and preserve cleanup and the order of observable effects.
- Enforce surprising invariant rules where state changes, and capture the counterexample in a focused test so a plausible simplification fails.

## Separate refactoring from behavior changes

- Complete preparatory structural tidying as strictly behavior-preserving steps before changing behavior so regressions stay easy to isolate.
- When in-scope code has grown bloated from layered patches, map its responsibilities, external contracts, live compatibility handling, and edge cases first, then rewrite and simplify within scope while preserving observable behavior before adding new functionality.
- When the target path lacks tests, restrict pre-test edits to minimal, mechanical, signature-preserving seam cuts—or isolate new pure decision logic in a directly testable helper at the owning boundary—and defer deeper tidying until characterization checks pass.
- Migrate shared interfaces, schemas, or persisted formats in expand–migrate–contract stages when old and new versions coexist across consumers, stored data, or rollback windows: add compatibly, backfill or dual-read/write idempotently, cut over, and remove the old form only after rollback no longer depends on it. When all callers deploy atomically and no compatibility constraint remains, update both sides together. See [refactoring examples](references/refactoring-examples.md) for additional contrasts.

## Examples

**Expose effects at the call site.** If `save(invoice, true)` also emails the customer, `save(invoice, emailCustomer: true)` makes that effect visible; `save(invoice, enabled: true)` still requires a lookup.

**Place invariants in the owning layer.** Instead of checking duplicate account merges in an HTTP handler where a 500 occurred, trace the write path to the domain or store boundary that owns account uniqueness so CLI, queue, and API callers share the same guarantee.

References: John Ousterhout, *A Philosophy of Software Design*; Kent Beck, *Tidy First?*; Michael C. Feathers, *Working Effectively with Legacy Code*; David L. Parnas, *On the Criteria To Be Used in Decomposing Systems into Modules* (CACM 1972); Yaron Minsky, *Effective ML*; Alexis King, *Parse, Don't Validate*; Alex Kladov (matklad), *What Is an Invariant?*; Cory Benfield, *Sans-I/O*.
