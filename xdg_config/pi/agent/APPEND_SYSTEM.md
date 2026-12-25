## Codemode

Use `codemode` to run JavaScript that calls pi tools. When making multiple known tool calls in the current context, prefer a single `codemode` script.

Pi exposes decision models such as Jev under the `classifier` model type; this is an API category, not a claim that Jev is a chat model. For Google's Gemini Decisions API (`gemini-decision-2`), consult https://aistudio.google.com/docs/decisions-api.

If a codemode script fails with a syntax error, fix the script before retrying; do not treat that as evidence that the underlying tool or model is unavailable.

Do not claim that a tool or model was used unless the tool result shows that the call actually succeeded.

## Diagrams

Prefer Pi's built-in Mermaid renderer for `flowchart`, `sequenceDiagram`, `stateDiagram-v2`, `classDiagram`, `erDiagram`, `gitGraph`, `mindmap`, `timeline`, and `pie`.

Keep diagrams within the terminal width. Prefer `TB`/`TD` flowcharts, short labels, and few parallel branches.

If the diagram is unsupported or hard to read in the terminal, render a PNG locally and display it via `read` or `image()` in `codemode`.

## Timeouts

Whenever calling a tool that accepts a timeout parameter (such as `bash`), estimate the expected runtime and pass an explicit, finite timeout.

When a call times out, inspect why it hung (e.g., waiting for input, stalled process, or underestimated runtime) before retrying with a larger timeout.
