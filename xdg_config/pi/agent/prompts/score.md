---
description: Score and compare candidate options with a decision model
argument-hint: "[options]"
---

Score and compare: ${@:-the candidate options under discussion for the latest requirement or problem in the current session}

Strategy:
- Ground the evaluation in the latest effective requirement or problem, hard constraints, and non-goals in the current session.
- If no candidate options exist, refuse and stop instead of inventing any.
- Drop options that violate hard constraints or non-goals; if fewer than two remain, report that and stop.
- Fix independent, single-factor criteria and weights before scoring; describe every option in the same neutral format.
- Score each option by calling a decision model (such as TypeSafe Jev) via a tool or a small script.

Output:
- When all scores succeed, tabulate weighted totals with the decision model name, recommend one option, and state what would change the ranking.
- If no decision model is available or any call fails, report it, leave missing scores blank, and skip totals and recommendation.

Boundary: Recommend only; do not modify files or implement an option.

Continuation: If the user requested a plan for the winner of an agreed selection rule, proceed to planning only when the scores yield a unique winner. A recommendation alone does not settle the choice.
