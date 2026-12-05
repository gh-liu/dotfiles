---
name: visual-explanation
description: Explain engineering relationships, execution flows, comparisons, changes, or UI behavior with a minimal diagram, table, diff, or screenshot grounded in evidence. Use when asked to diagram or visualize a system, or when a structure, call sequence, state transition, option comparison, code diff, or UI change is clearer visually than in prose, rather than for browser automation or QA tasks.
metadata:
  kind: tactic
---

# Visual explanation

Use a minimal, evidence-grounded diagram, table, diff, or screenshot only when it explains a system or change more clearly than prose; if one sentence makes it clear, use text.

## Choose the visual form

| Reader's question | Visual form |
| --- | --- |
| Which condition changes the path or state? | Pseudocode showing conditions and outcomes. |
| What contains what? | Text tree for hierarchy and composition. |
| Who calls whom, and where does the result return? | Mermaid sequence diagram (or compact text/ASCII call flow when unrendered). |
| How do states transition or data flow? | Mermaid state diagram or flowchart (or text/ASCII flow when unrendered). |
| How do options or cases compare across attributes? | Markdown table with parallel columns. |
| How do metrics vary across inputs or time? | Chart (or compact summary table in plain text) with labeled axes and units. |
| Which step changed in code or design? | Diff with enough context to locate the change. |
| How does the UI look or change after an action? | Real app screenshot (static or before/after) when running the app is feasible. |

## Ground and adapt to the medium

- Verify every current-behavior relationship against code, configuration, logs, or test results and cite supporting locations; mark statically unverified dispatch paths or runtime branches as unverified, and label planned elements explicitly so they are not mistaken for current behavior.
- Match the output medium: use compact text trees, pseudocode, Markdown tables, or simple ASCII flows where Mermaid cannot render, and keep copyable commands or code as plain text.
- When the real app is unavailable for UI explanations, prefer a minimal HTML/SVG prototype where previewable—or a text wireframe in plain-text or read-only sessions—over a generated image; reserve generated images for visual concepts and mark what still needs verification in the real app.

## Keep the visual minimal

- Include only the participants, states, edges, or columns needed to answer the question, dropping decorative boxes and redundant labels; split a visual that answers two different questions instead of enlarging it.
- Keep one abstraction level per diagram instead of mixing services with individual functions, label every edge or column header with what it carries, and add a brief legend when shapes or line styles carry meaning.
- For quantitative comparisons, prefer aligned positions on shared scales (bars, dots, lines, or small multiples) over areas, angles, or color gradients.

## Examples

**Trim a sequence diagram to the answer.** To show why a webhook retries twice after saving, include only `Gateway`, `Handler`, and `DB` with the timeout edge—omit internal logger, metrics, and middleware boxes that do not affect retry behavior.

**Compare options in a table instead of nested prose.** When weighing three caching strategies across consistency, failure mode, and invalidation cost, use a three-row Markdown table with parallel columns rather than a multi-paragraph narrative.

References: Edward R. Tufte, *The Visual Display of Quantitative Information*; Simon Brown, *The C4 Model for Visualising Software Architecture*; Jill H. Larkin and Herbert A. Simon, *Why a Diagram is (Sometimes) Worth Ten Thousand Words* (Cognitive Science 1987); William S. Cleveland and Robert McGill, *Graphical Perception* (JASA 1984).
