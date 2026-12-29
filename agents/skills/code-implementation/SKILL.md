---
name: code-implementation
description: Structure non-trivial code changes and refactors. Use when improving readability at call sites or in complex control flow, decomposing modules around likely changes, modeling states in types, enforcing write-boundary, concurrency, loop-cursor, or security invariants, migrating shared interfaces in stages, or separating behavior-preserving changes from new functionality.
metadata:
  kind: strategy
---

# Code implementation

Structure non-trivial code changes around stable module boundaries, behavior-preserving refactor steps, and self-enforcing interfaces and invariants. For a readability refactor, start where the reader loses the thread. Skip trivial local edits that introduce no new state, concurrency, or boundary risk.

## Decompose around change, not steps

- Inspect surrounding callers, dependency manifests, data ownership, and error conventions before reshaping code so new boundaries fit existing seams and reuse standard-library or existing-dependency capabilities without adding packages.
- Trace the call chain, data flow, and parallel repository implementations to find the layer that owns each decision's state or contract. If ownership conflicts across layers, align on placement before editing.
- Weigh the propagation cost of codebase-wide invariants before adopting them. A strong invariant should simplify the common workload rather than forcing every caller to pay for a rare edge case.
- Decompose modules around design decisions likely to change (data representations, wire or storage formats, external policies) rather than sequential execution steps, favoring deep modules with narrow interfaces over shallow pass-through wrappers.
- For stateful protocols or time-driven workflows, keep the core state machine pure with injected inputs and timestamps (Sans-I/O), and push sockets, timers, and concurrency into a thin outer adapter.
- Extract a helper or module only when it reduces caller cognitive load, shares non-trivial logic, or owns a distinct invariant; inline single-use forwarding wrappers and split large files only when they mix unrelated change axes, not to hit a line limit.
- Keep the main flow at one level of abstraction: call whole actions such as `save(order)` and let each action own its internal steps. Do not spell those steps out in the caller as `validate(order)`, `normalize(order)`, and `persist(order)` unless the caller owns that sequence and must react to each step.

## Make states and interfaces self-enforcing

- Perform cheap auth or size guards before expensive parsing when DoS matters. Separate syntax parsing from object-level authorization and tenant scoping, canonicalize file paths before containment checks, and keep credentials or tokens out of error payloads and logs.
- Replace scattered boolean flags and mutually dependent optional fields with explicit tagged states or sum types so illegal state combinations cannot be constructed.
- Distinguish facts that remain true for a value from facts that can change across an `await`, I/O call, or concurrent write. A typed account ID guarantees syntax; enforce uniqueness and state transitions at the shared write boundary.
- Bound concurrent fan-out over caller-supplied inputs, never hold database transactions open across outbound network calls, and propagate cancellation signals with cleanup on early error returns.
- For finite control lifecycles, centralize `State × Event -> State` transitions in one table or match expression and handle undefined transitions explicitly instead of swallowing them in a catch-all branch.
- For non-trivial loops, cursors, or index intervals, state the boundary invariant explicitly and make each branch preserve it rather than patching off-by-one errors with trial-and-error `+1`/`-1` tweaks.
- Derive or reuse types directly from libraries and source schemas instead of mirroring parallel definitions that drift out of sync.
- Define harmless edge cases out of existence where domain semantics allow, rather than forcing boilerplate error handling onto callers.

## Make intent visible at the point of use

- Read the call without opening the implementation. If the reader must look up a flag, unit, or side effect, use a named argument, a value with an explicit unit, or a verb that names the effect.
- Name a compound condition after the decision it represents. Keep a simple comparison inline when a name would only repeat it. Preserve short-circuit evaluation when extracting predicates.
- Use guard clauses for cases that end the operation. Keep alternatives together when they represent equally important outcomes. Preserve cleanup and the order of observable effects.
- If a surprising rule protects an invariant, enforce it where the state changes. Capture the counterexample in a focused test so a plausible but incorrect simplification fails.

## Separate refactoring from behavior changes

- Complete preparatory structural tidying as strictly behavior-preserving steps before changing behavior so regressions stay easy to isolate.
- When in-scope code has grown bloated from layered patches, prefer rewriting and simplifying it within scope over stacking another patch: map its current responsibilities, external contracts, live compatibility handling, and edge cases first, then rewrite to preserve observable behavior before adding new functionality.
- When the target path lacks tests, restrict pre-test edits to minimal, mechanical, signature-preserving seam cuts—or isolate new pure decision logic in a directly testable helper called at the owning boundary rather than wrapping callers—and defer deeper tidying or rewrites until characterization checks pass.
- Migrate shared interfaces, schemas, or persisted formats in expand–migrate–contract stages when old and new versions coexist across consumers, stored data, or rollback windows: add the new form compatibly, backfill or dual-read/write idempotently, cut over, and remove the old form only after rollback no longer depends on it. When all callers can change atomically and no compatibility constraint remains, update both sides together.

## Examples

**Expose effects at the call site.** If `save(invoice, true)` also emails the customer, `save(invoice, emailCustomer: true)` makes that effect visible. `save(invoice, enabled: true)` still requires a lookup.

**Deep module over pass-through wrappers.** Instead of splitting one flow into `OrderValidator`, `OrderNormalizer`, and `OrderPersister` classes that forward payloads step by step, hide those details behind one `OrderStore.save(rawOrder)` boundary with a narrow interface.

**One abstraction level in the main flow.** Instead of writing `validate(order); normalize(order); persist(order)` in the checkout flow, call `save(order)` and keep those steps inside that action. List the steps in the caller only when checkout itself must stop, retry, or branch on each step.

**Place invariants in the owning layer.** Instead of checking duplicate account merges in an HTTP handler where a 500 occurred, trace the write path to the domain or store boundary that owns account uniqueness so CLI, queue, and API callers share the same guarantee.

**Explicit states over boolean flags.** Instead of tracking `{ isLoading, isError, data, error }` where `isLoading` and `isError` can both be true, model a tagged state—`idle`, `loading`, `ready(data)`, or `failed(error)`—so every state carries only its valid payload.

**Define errors out of existence.** Instead of making `unset(key)` throw `KeyNotFoundError` and forcing every cleanup caller to catch it, define `unset(key)` as ensuring `key` is absent so missing keys succeed as a no-op.

**Separate tidying from feature work.** When adding retry budgets requires extracting a transport helper from a long client method, extract the helper without altering behavior first, verify existing checks pass, then add the retry policy in the next step.

References: John Ousterhout, *A Philosophy of Software Design*; Kent Beck, *Tidy First?*; Michael C. Feathers, *Working Effectively with Legacy Code*; David L. Parnas, *On the Criteria To Be Used in Decomposing Systems into Modules* (CACM 1972); Yaron Minsky, *Effective ML*; Alexis King, *Parse, Don't Validate*; Alex Kladov (matklad), *What Is an Invariant?*; Cory Benfield, *Sans-I/O*.
