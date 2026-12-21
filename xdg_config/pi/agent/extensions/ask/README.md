# Interactive questions (`ask_question`)

Use `ask_question` to resolve 1–5 related, non-trivial requirements, trade-offs, or scope choices in one turn. Ask trivial yes/no questions in plain text instead.

## Single vs. multi-select

- **Single-select (`multiSelect: false`, default)**: Use when choices are mutually exclusive. Navigate with `↑`/`↓` and pick immediately with `enter` or `1`–`9` (or choose `Write-in...` for custom text).
- **Multi-select (`multiSelect: true`)**: Use whenever multiple options can apply at the same time (e.g. features, checks, or goals). Do not add "select all that apply" to the question text—the UI renders `[ ]`/`[x]` checkboxes and a `Select all that apply` hint with a live `(N selected)` count automatically.
  - **Controls**: Toggle options with `space` or `1`–`9`; open `Write-in...` to attach optional custom text without submitting immediately; press `enter` to confirm all selected items (if nothing is checked and no write-in is entered, `enter` selects the focused option).
- **Model output format**:
  - Single-select returns:
    ```text
    Q1: <question>
    Answer: <option>
    ```
    (or `Answer (write-in): <text>` when answered via write-in).
  - Multi-select returns one option per bullet line so option labels containing `;` or other punctuation stay unambiguous:
    ```text
    Q1: <question>
    Answers (multi-select, N chosen):
    - <option A>
    - <option B>
    Write-in: <custom text, if any>
    ```

## Return semantics & non-TUI fallback

- Each question resolves to `status: "answered"` (with `selected` options and/or `customText`) or `status: "skipped"`.
- If the user cancels (`ctrl+c` or `AbortSignal`), `details.cancelled` is `true`—stop and do not guess an answer.
- Deactivated automatically on `session_start` in non-TUI modes (`print`, `json`, `rpc`); if invoked directly in non-TUI modes or on invalid input, returns `isError: true` with `details.error` (`details.cancelled = false`) without blocking.
- Never block asking the user if optional pre-scoring via a classifier model fails or is unavailable.
