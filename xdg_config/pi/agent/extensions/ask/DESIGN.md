# ask_question design

This document records implementation and UI details for maintainers. The tool contract and model-facing calling guidance remain in `README.md` and the tool schema.

## Inline interaction

- Single-select renders a focused option and confirms immediately with `enter` or a numeric shortcut.
- Multi-select renders checkboxes, allows toggling options, and confirms the accumulated selection with `enter`.
- `Write-in...` opens an inline text input for optional custom text.
- The prompt renders the selection mode and selected-count hint rather than requiring the model to add UI wording to the question.

## State and rendering

Question state distinguishes the active question, selected options, optional custom text, answered questions, and skipped questions. Rendering is kept separate from normalization and answer formatting so non-TUI validation can fail without entering an interactive prompt.

The tool is disabled at `session_start` for non-TUI modes. Direct invocation in those modes returns an error instead of blocking. Cancellation propagates through the `AbortSignal` and produces a cancelled result; callers must not interpret it as an answer.
