---
description: Compare options using measurements, model judgments, and weighted scores
argument-hint: "[candidate options]"
---

Score and compare: ${@:-the candidate options under discussion for the latest requirement or problem in the current session}

Strategy:
- Ground the evaluation in the latest effective requirement or problem, hard constraints, and non-goals in the current session.
- If there are no candidates, ask for them and stop. Do not invent options.
- Check each candidate against the hard constraints and non-goals. Exclude proven violations and explain why. If any remaining candidate's eligibility is uncertain, state what evidence is missing and stop before scoring, ranking, or recommending.
- If fewer than two eligible options remain, report their status and stop without declaring a winner.
- Before scoring, choose independent criteria, weights that sum to 1, and an anchored 0–1 scale for each criterion, with higher values always preferred. Describe options in the same neutral format.
- Use agreed weights where available. Base proposed weights on stated priorities, label them as assumptions, and check whether other plausible weights consistent with those priorities change the leader.
- Map measurements directly to the scale. For criteria requiring judgment, ask the decision model to select a defined rating from the supplied evidence. Keep model confidence separate from the rating.

Output:
- Show each criterion’s weight, scale, evidence, score, and model name where used. If required evidence or a required decision model is unavailable, or a scoring call fails, leave missing scores blank and skip totals, ranking, and recommendation.
- With complete scores, compute each total in code as the sum of weight × score. If plausible weights change the leader, show which option wins under each weighting and withhold a recommendation. Otherwise, recommend the unique leader or report tied leaders together. State what would change the ranking.

Boundary: Recommend only and leave the final choice to the user; do not modify files or implement an option.
