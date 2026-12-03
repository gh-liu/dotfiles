# Interactive questions (`ask_question`)

`ask_question({ questions })` presents 1–5 structured multiple-choice questions to the user in Pi's inline TUI area and returns their answers (or skipped/cancelled states). Only the main model can call it (`exposure: "model-only"`, `executionMode: "sequential"`).

## When to use

- Clarifying ambiguous requirements, design trade-offs, or scope choices where concrete options help the user decide quickly.
- Collecting 1–5 related decisions in a single round-trip instead of back-and-forth plain text.
- Do **not** use for trivial yes/no confirmations—ask those directly in plain text.

## Parameters

`questions` is an array of 1–5 objects:

- `question` (`string`, required): The question text. Do not add numbering (`1.`, `Question 1:`) or `"select all that apply"` hints—the UI adds both.
- `options` (`string[]`, required, at least 2 items): Unnumbered choice strings without an `"Other"` option—the UI automatically numbers items and appends `Write-in...`. Place a recommended option first and prefix it with `(Recommended) `.
- `multiSelect` (`boolean`, optional, default `false`): Allow selecting multiple choices (and optionally combining them with a `Write-in...` note).

## Scoring options before asking

- For non-trivial engineering trade-offs where the recommended choice is not obvious, score the candidate options with an available `classifier` (decision) model via `codemode` on independent, single-factor criteria before calling `ask_question`.
- Place the highest-scoring option first, prefix it with `(Recommended) `, and optionally include the score or decisive difference concisely in the option text or brief context above.
- Skip classifier scoring for pure personal preferences (such as naming or formatting taste), or when no classifier model is configured/reachable; do not block asking the user when scoring fails.

## Keyboard interaction

| Mode | Key | Action |
|---|---|---|
| Option list | `↑`/`↓` or `tui.select.up`/`down` (`ctrl+p`/`ctrl+n`) | Move cursor |
| Option list | `1`–`9` | Quick-select (single-select) or toggle (multi-select) option |
| Option list | `space` (multi-select) | Toggle focused option, or open `Write-in...` editor |
| Option list | `←`/`→` or `Shift+Tab`/`Tab` (multi-question) | Move to previous / next question (preserves prior answers) |
| Option list | `enter` | Confirm current question (or open `Write-in...` when focused) |
| Option list | `esc` | Skip current question and advance (finishes on last question) |
| Any | `ctrl+c` | Cancel the entire question prompt without aborting the session |
| Write-in editor | `enter` / `shift+enter` / `esc` | Submit text / insert newline / return to list (keeps draft) |

## Return semantics & non-TUI fallback

- Each question resolves to `status: "answered"` (with `selected` options and/or `customText`) or `status: "skipped"`.
- If the user cancels (`ctrl+c` or `AbortSignal`), `details.cancelled` is `true` and the text result instructs the model not to guess.
- In non-TUI modes (`print`, `json`, `rpc`) or on invalid inputs, the tool returns `isError: true` with the error message in `content` and `details.error` (`details.cancelled = false`) without blocking.

## Transcript display

The tool uses `renderShell: "self"` to render frameless `? <question>` / `> <answer>` pairs after completion (both live and on `/resume` / `/tree`). Clicking the result or toggling tool expansion (`app.tools.expand`) shows the original options beneath each question.
