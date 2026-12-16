---
description: Explore distinct candidate solutions and compare trade-offs without recommending or modifying code
argument-hint: "[problem or requirement]"
---

Explore candidate solutions for: ${@:-the latest problem or requirement in the current session}

Strategy:
- If no concrete problem or requirement is provided or under discussion, ask for one and stop instead of guessing.
- Combine the latest effective user constraints and non-goals in the current session with constraints supported by the code, its contracts, and external references when relevant.
- Identify genuinely distinct viable solutions that meet those constraints, including the smallest change that works. If only one solution fits, explain why instead of inventing a second.

Output:
- Lead with the constraints, then compare the solutions side by side on how they differ, where each could fail, and which assumptions remain unverified.
- Include a minimal diagram when solutions differ in component boundaries or control/data flow (omit for local or purely parametric differences).

Boundary: Leave the choice to the user; do not recommend a solution, modify files, or implement it.
