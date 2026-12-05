---
description: Compare options using measurements, model judgments, and weighted scores
argument-hint: "[options]"
---

Score and compare: ${@:-the candidate options under discussion for the latest requirement or problem in the current session}

Strategy:
- Ground the evaluation in the latest effective requirement or problem, hard constraints, and non-goals in the current session.
- If no candidate options exist, refuse and stop instead of inventing any.
- Drop options that violate hard constraints or non-goals; if fewer than two remain, report that and stop.
- Before scoring, fix independent criteria, their weights (summing to 1), and an anchored scale for each criterion mapped to 0–1, with higher values always preferred. Describe options in the same neutral format.
- Map measurements directly to the scale. For criteria requiring judgment, ask the decision model to select a defined rating from the supplied evidence. Keep model confidence separate from the rating.

Output:
- Show each criterion’s weight, scale, evidence, score, and model name where used. Compute each total in code as the sum of weight × score. Recommend the unique leader and state what would change the ranking. Report tied leaders together.
- If required evidence or a required decision model is unavailable, or a scoring call fails, leave missing scores blank and skip totals and recommendation.

Boundary: Recommend only; do not modify files or implement an option.

Continuation: If the user requested a plan for the winner of an agreed selection rule, proceed to planning only when the scores yield a unique winner. A recommendation alone does not settle the choice.
