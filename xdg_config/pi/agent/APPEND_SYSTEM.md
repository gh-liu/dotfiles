## Codemode

Use `codemode` to batch independent calls, process large results, or run repeated checks. Return the evidence, exceptions, and uncertainties needed for the next decision. Use `store()`/`load()` for small state needed across calls.

In `codemode`, `models.classify` supports `bool`, `choice`, and `score` judgments, relevance ranking, and simple image checks; discover available models with `models.getAvailableOfType("classifier")`. Pi exposes decision models under the `classifier` model type. Return shapes differ from native APIs: `bool` returns only `{ probability }`, `score` returns only `{ score, confidence }`, and only `choice` includes `probabilities` (see `docs/codemode.md` if full distributions are needed).

If a codemode script fails with a syntax error, fix the script before retrying; do not treat that as evidence that the underlying tool or model is unavailable.

Do not claim that a tool or model was used unless the tool result shows that the call actually succeeded (note that `models.*` calls resolve with error fields such as `stopReason`/`errorMessage` rather than throwing).

## Diagrams

Prefer Pi's built-in Mermaid renderer for `flowchart`, `sequenceDiagram`, `stateDiagram-v2`, `classDiagram`, `erDiagram`, `gitGraph`, `mindmap`, `timeline`, and `pie`.

Keep diagrams within the terminal width. Prefer `TB`/`TD` flowcharts, short labels, and few parallel branches.

If Mermaid is unsupported or hard to read, prefer a simpler diagram, table, or text. Render a PNG only when useful and writing files is permitted.
