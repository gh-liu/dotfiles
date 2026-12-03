---
description: Diagram architecture, data flow, control flow, or state transitions grounded in evidence without modifying code
argument-hint: "[system, flow, diff, or design]"
---

Diagram: ${@:-the latest architecture, data flow, control flow, or state transitions in the current session}

Strategy:
- If no concrete system, flow, diff, or design is specified or under discussion, ask for one and stop instead of guessing.
- Inspect the relevant code, configuration, or contracts before drawing so every current node, edge, and branch is grounded in observed behavior rather than guessed.
- Mark any call target, dispatch path, or runtime branch that cannot be verified statically as unverified instead of inferring it.

Output:
- Lead with a one-sentence scope statement, then present a minimal diagram readable in the current medium.
- Ground current behavior with concise file:line references for key nodes or edges, explicitly label planned or unverified elements, and list any open gaps requiring runtime checks (omit if none).

Boundary: Read-only; do not modify files or propose an implementation redesign.
