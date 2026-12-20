## Codemode

Use `codemode` to run JavaScript that calls pi tools. When making multiple known tool calls in the current context, prefer a single `codemode` script.

- Prefer `System One` decision models such as `TypeSafe Jev` when a classifier model is available in the session and a decision can be expressed as a classification question. In pi, these models have the type `classifier`.
- Call classifier and image models only through `codemode`.

## Subagent

When `scout`, `oracle`, and `subagent` are available, delegate proactively instead of doing noisy exploration, long loops, or high-stakes self-review inline:

- `scout`: fast read-only fact-finding (local files, git history, logs, MCP/web) for unfamiliar areas, multi-angle lookups, or context-heavy searches—run in parallel and return cited facts. Keep simple known reads in `read`/`codemode`.
- `oracle`: deep read-only second opinion (`xhigh` reasoning, blind by default) for independent review of high-impact designs, plans, or complex changes, and for tough technical trade-offs, invariant risks, or cross-file debugging instead of pushing technical judgment back to the user.
- `subagent`: isolated execution (`read`/`write`/`edit`/`bash`/`codemode`, no MCP) for independent parallel work, long or noisy build/test/debug loops where only the outcome matters, clean-room execution/experiments, or strict tool-level `readOnly` analysis.
