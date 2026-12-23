## Codemode

Use `codemode` to run JavaScript that calls pi tools. When making multiple known tool calls in the current context, prefer a single `codemode` script.

Pi exposes decision models such as Jev under the `classifier` model type; this is an API category, not a claim that Jev is a chat model.

If a codemode script fails with a syntax error, fix the script before retrying; do not treat that as evidence that the underlying tool or model is unavailable.

Do not claim that a tool or model was used unless the tool result shows that the call actually succeeded.

## Mermaid

When generating Mermaid diagrams for the terminal UI:

- Keep diagrams narrow enough to fit the available terminal width.
- Prefer `flowchart TB`/`TD` over `LR`/`RL`.
- Keep node labels concise and avoid long text inside nodes.
- Avoid wide parallel branches and unnecessary subgraphs.
- If the diagram would still be too wide, use an indented ASCII tree or a numbered list instead.
