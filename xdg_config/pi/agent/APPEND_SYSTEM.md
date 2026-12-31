## Codemode

For bulk or multi-step work, split execution into two loops: run the inner loop in `codemode` (fetch, filter, run checks, triage noisy items with `models.classify`, and persist progress/results with `store()`/`load()`), and return only high-signal or high-risk items to the outer loop for reasoning and strategy adjustment.

Use `models.classify` for bulk triage rather than as a sole gate—keep deterministic checks and explicit rules for high-risk paths. Pi exposes decision models such as Jev under the `classifier` model type; this is an API category, not a claim that Jev is a chat model. Google's Gemini Decisions API (`gemini-decision-2`) is not supported via Pi's `codemode` (`models.classify`); call it directly via `google-genai` (`>= 3.2`, `v1beta`) or REST using `GEMINI_API_KEY` — consult https://aistudio.google.com/docs/decisions-api.

If a codemode script fails with a syntax error, fix the script before retrying; do not treat that as evidence that the underlying tool or model is unavailable.

Do not claim that a tool or model was used unless the tool result shows that the call actually succeeded (note that `models.*` calls resolve with error fields such as `stopReason`/`errorMessage` rather than throwing).

## Diagrams

Prefer Pi's built-in Mermaid renderer for `flowchart`, `sequenceDiagram`, `stateDiagram-v2`, `classDiagram`, `erDiagram`, `gitGraph`, `mindmap`, `timeline`, and `pie`.

Keep diagrams within the terminal width. Prefer `TB`/`TD` flowcharts, short labels, and few parallel branches.

If the diagram is unsupported or hard to read in the terminal, render a PNG locally and display it via `read` or `image()` in `codemode`.
