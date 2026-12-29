# State, concurrency, loop, and security invariants

Detailed invariant patterns for [code implementation](../SKILL.md).

## Trust and security boundaries

- Perform cheap auth or size guards before expensive parsing when DoS matters.
- Separate syntax parsing from object-level authorization and tenant scoping.
- Canonicalize file paths before containment checks.
- Keep credentials, tokens, and internal secrets out of error payloads and logs.

## State machines and Sans-I/O

- For stateful protocols or time-driven workflows, keep the core state machine pure with injected inputs and timestamps (Sans-I/O), and push sockets, timers, and concurrency into a thin outer adapter.
- For finite control lifecycles, centralize `State × Event -> State` transitions in one table or match expression and handle undefined transitions explicitly instead of swallowing them in a catch-all branch.

## Concurrency and resource lifetimes

- Bound concurrent fan-out over caller-supplied inputs.
- Never hold database transactions open across outbound network calls.
- Propagate cancellation signals and release resources cleanly on early error returns.

## Loops, cursors, and intervals

- For non-trivial loops, cursors, or index intervals, state the boundary invariant explicitly (for example, half-open `[start, end)`) and make each branch preserve it rather than patching off-by-one bugs with trial-and-error `+1`/`-1` tweaks.
