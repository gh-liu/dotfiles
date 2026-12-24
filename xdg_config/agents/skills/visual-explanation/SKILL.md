---
name: visual-explanation
description: Make a visual explanation of a technical question. Use when choosing and simplifying a diagram, table, chart, diff, or screenshot to match the reader’s question, ground it in evidence, or adapt it to the output medium. Skip prose that is already clearer than a visual.
metadata:
  kind: tactic
---

# Visual explanation

Choose the simplest visual explanation that answers a technical question. A useful diagram, comparison, or screenshot makes one relationship easier to see. If one sentence is clearer, use prose.

## Choose the visual that answers the question

- **Structure and behavior:** Use a tree for containment, a sequence diagram for calls and returns, and a state diagram or flowchart for transitions. Use pseudocode when the branching condition matters more than the path.
- **Comparisons:** Use a table to compare options across the same attributes. For trends or quantities, prefer a chart with labeled axes and units. Use aligned positions on a common scale rather than area or color intensity.
- **Changes:** Use a diff with enough context to locate a code or design change. For a UI change, show an actual screenshot or a before/after pair when the app can run.

## Ground the visual in evidence

- Distinguish observed behavior from inferred paths and proposed changes. Flag runtime branches that static inspection cannot confirm. A mockup is not evidence that an interface works.
- If the app is unavailable, use a small HTML or SVG prototype where previewable, or a text wireframe in plain text or read-only settings. Identify what still needs verification. Reserve generated images for visual concepts.

## Adapt and simplify the presentation

- Use Mermaid where supported. In plain text, use an ASCII flow, tree, table, or pseudocode. Leave commands and source code as copyable text.
- Show only the participants, states, relationships, or columns the reader needs. Split unrelated questions into separate visuals. Keep one level of abstraction per diagram.
- Label arrows with what they carry and columns with what they measure. Add a short legend when line styles or shapes have meaning.
- Give important distinctions a cue that survives loss of color, such as a direct label or a line style. For a complex image, include the conclusion and enough text or tabular data to recover the relevant comparison without seeing it.

## Examples

**Trim a sequence diagram to the answer.** To explain why a webhook retries twice after saving, show only `Gateway`, `Handler`, and `DB` with the timeout edge—omit internal logger, metrics, and middleware boxes that do not affect retry behavior.

**Separate planned from current elements.** In a migration flowchart, tag the new outbox worker `(planned)` and dashed edges so readers do not assume the worker already runs in production.

References: Edward R. Tufte, *The Visual Display of Quantitative Information*; Simon Brown, *The C4 Model for Visualising Software Architecture*; William S. Cleveland and Robert McGill, *Graphical Perception* (JASA 1984); W3C WAI, *Complex Images*.
