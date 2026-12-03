---
description: Diagram architecture, data flow, control flow, or state transitions grounded in evidence without modifying code
argument-hint: "[system, flow, diff, or design]"
---

Diagram: ${@:-the latest architecture, data flow, control flow, or state transitions in the current session}

Strategy:
- If no concrete system, flow, diff, or design is specified or under discussion, ask for one and stop instead of guessing.
- Inspect the relevant code, configuration, or contracts before drawing so every current node, edge, and branch is grounded in observed behavior rather than guessed.
- Choose the diagram type and abstraction level that best answers the question (component boundaries, call sequence, control flow, data flow, or state transitions); omit elements that do not affect the answer, and split into separate views instead of mixing abstraction levels.
- If a call target, dispatch path, or runtime branch cannot be verified statically, mark it as unverified instead of inferring it.

Output:
- Lead with a one-sentence scope statement, then present the diagram in a form readable in the current medium (such as Mermaid where rendered, or compact ASCII/text trees in plain terminals).
- Ground current behavior with concise file:line references for key nodes or edges, explicitly label any planned or unverified elements, and list any open gaps that require runtime checks (omit if none).

Boundary: Read-only; do not modify files or propose an implementation redesign.
