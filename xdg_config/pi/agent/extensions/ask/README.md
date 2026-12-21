# Interactive questions (`ask_question`)

Use `ask_question` to resolve 1–5 related, non-trivial requirements, trade-offs, or scope choices in one turn. Ask trivial yes/no questions in plain text instead.

## Single vs. multi-select

- **Single-select**: Use when choices are mutually exclusive. Mark `(Recommended)` only when clear objective engineering evidence or constraints support a default; recommendations are optional.
- **Multi-select**: Use whenever multiple options can apply at the same time (e.g. features, checks, or goals). Keep choices neutral rather than marking one recommendation. Do not add "select all that apply" to the question text; the interaction supplies that guidance.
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

- Each question resolves to an answered or skipped status, with selected options and/or custom text when answered.
- If the user cancels, the result is marked cancelled—stop and do not guess an answer.
- The tool is deactivated automatically at session start in non-interactive modes; direct invocation there or invalid input returns an error without blocking.
