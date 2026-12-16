---
description: Compare options using measurements, model judgments, and weighted scores
argument-hint: "[candidate options]"
---

Score and compare: ${@:-the candidate options under discussion for the latest requirement or problem in the current session}

Strategy:
- Ground the evaluation in the latest effective requirement or problem, hard constraints, and non-goals in the current session.
- If no candidate options exist, refuse and stop instead of inventing any.
- Drop options that violate hard constraints or non-goals; if fewer than two remain, report that and stop.
- Before scoring, choose independent criteria, weights that sum to 1, and an anchored 0–1 scale for each criterion, with higher values always preferred. Describe options in the same neutral format.
- Use agreed weights where available. Base proposed weights on stated priorities, label them as assumptions, and check whether other plausible weights consistent with those priorities change the leader.
- Map measurements directly to the scale. For criteria requiring judgment, ask the decision model to select a defined rating from the supplied evidence. Keep model confidence separate from the rating.

Output:
- Show each criterion’s weight, scale, evidence, score, and model name where used. Compute each total in code as the sum of weight × score.
- If an unresolved trade-off changes the leader, show which option wins under each weighting instead of recommending one. Otherwise, recommend the unique leader or report tied leaders together. State what would change the ranking.
- If required evidence or a required decision model is unavailable, or a scoring call fails, leave missing scores blank and skip totals and recommendation.

Boundary: Recommend only and leave the final choice to the user; do not modify files or implement an option.
