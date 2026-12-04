# Interactive questions (`ask_question`)

Use `ask_question` to resolve 1–5 related, non-trivial requirements, trade-offs, or scope choices in one turn. Ask trivial yes/no questions in plain text instead.

## Return semantics & non-TUI fallback

- Each question resolves to `status: "answered"` (with `selected` options and/or `customText`) or `status: "skipped"`.
- If the user cancels (`ctrl+c` or `AbortSignal`), `details.cancelled` is `true`—stop and do not guess an answer.
- In non-TUI modes (`print`, `json`, `rpc`) or on invalid input, the tool returns `isError: true` with `details.error` (`details.cancelled = false`) without blocking.
- Never block asking the user if optional pre-scoring via a classifier model fails or is unavailable.
