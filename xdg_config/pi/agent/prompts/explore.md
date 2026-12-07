---
description: Explore candidate options and compare trade-offs without modifying code
argument-hint: "[problem or requirement]"
---

Explore candidate options for: ${@:-the latest problem or requirement in the current session}

Strategy:
- If no concrete problem or requirement is provided or under discussion, ask for one and stop instead of guessing.
- Combine the latest effective user constraints and non-goals in the current session with constraints supported by the code, its contracts, and external references when relevant.
- Identify viable options that meet those constraints, including the smallest change that works. Before accepting an apparent binary compromise as inevitable, check whether a structural transform eliminates the contradiction and note its secondary cost. If only one option fits, explain why instead of inventing a second.

Output:
- Lead with the constraints, then compare the options side by side on how they differ, where each could fail, and which assumptions remain unverified.
- When options differ in component boundaries, data flow, or control flow, include a minimal diagram contrasting the structural differences (omit when differences are local or purely parametric).

Boundary: Leave the choice to the user; do not recommend an option, modify files, or implement it.

Continuation: If the user requested scores and at least two viable options remain, compare them using the scoring criteria. Leave the selection to the user.
