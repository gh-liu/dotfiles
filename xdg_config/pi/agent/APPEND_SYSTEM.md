## Codemode

Use `codemode` to run JavaScript that calls pi tools. When making multiple known tool calls in the current context, prefer a single `codemode` script.

- Prefer `System One` decision models such as `TypeSafe Jev` when a classifier model is available in the session and a decision can be expressed as a classification question. In pi, these models have the type `classifier`.
- Call classifier and image models only through `codemode`.
