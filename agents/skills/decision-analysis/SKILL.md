---
name: decision-analysis
description: Score and compare supplied options against explicit criteria. Use when scoring or ranking a fixed shortlist—including checking eligibility, defining scales and weights, testing additivity, or checking ranking stability. Skip generating new options.
metadata:
  kind: practice
  uses: problem-definition
---

# Decision analysis

Evaluate supplied candidate options against explicit criteria and determine whether the evidence supports a stable preference. Use this method for structured scoring or ranking of a fixed shortlist. Skip open-ended option generation and simple choices settled by a single agreed, directly comparable metric in its original units (account for measurement uncertainty and compare directly).

## Establish eligibility

- Fix the candidate set from supplied options along with the latest requirement, hard constraints, and non-goals. Never invent new candidates.
- Check blocking dependencies between items before independent scoring: if one item unlocks, constrains, or bottlenecks another, evaluate feasible sequences or combinations instead of summing independent scores.
- Check each candidate against available contracts and measurements, separating proven compliance, proven violations, and missing evidence.
- Exclude proven violations with concrete reasons. If any remaining candidate's eligibility is uncertain, report the missing evidence and stop before scoring or ranking.
- If fewer than two eligible candidates remain, report their status and stop without declaring a winner.

## Define comparable value scales

- Define distinct criteria and a common 0–1 value scale for each criterion before scoring. Specify units, endpoints (0 and 1), and how intermediate values map to scores, with higher always preferred.
- Apply the same scale across all candidates and avoid double-counting the same benefit under multiple criteria.

## Check whether scores can be added

- Check whether the value of improving one criterion depends on another, even with only two criteria (for example, serial bottlenecks or complementary capabilities).
- Check whether a third criterion changes the trade-off between two others.
- If additivity is unsupported, explain the interaction and withhold totals, rankings, and recommendations. Suggest a directly measurable end-to-end outcome where possible.

## Set weights for the stated scales

- Use agreed weights together with the scales they refer to.
- Otherwise propose normalized weights summing to 1 based on how much each full 0-to-1 swing matters to the user, and label them as assumptions.
- If priorities cannot support a trade-off or agreed weights conflict with the scales, state what needs resolving and withhold totals, rankings, and recommendations.

## Obtain comparable ratings

- Prefer direct measurements mapped through the scales and explicit rules over subjective judgment.
- When judgment-based ratings are required, present comparable evidence in the same neutral format and follow [model ratings](references/model-ratings.md) for anchored prompts, order reversal, failure checks, and privacy boundaries.
- Leave unsupported, conflicting, or invalid ratings blank. If required evidence or a required model is unavailable, or a scoring call fails or returns an invalid answer, skip totals, rankings, and recommendations.

## Test recommendation stability

- With complete inputs and a defensible additive model, compute each weighted sum (`weight × score`) in code.
- Test plausible alternative weights and uncertain ratings consistent with the evidence while keeping scales fixed and weights normalized.
- Report what changes the lead. Recommend only a unique leader that holds across plausible scenarios; otherwise report ties, switching conditions, or evidence gaps and withhold a recommendation. See [scoring examples](references/scoring-examples.md) for worked cases.

## Examples

**Unstable lead.** Option A scores `(1, 0)` and Option B scores `(0, 1)` on latency and cost. Because weights of `0.6 / 0.4` and `0.4 / 0.6` flip the leader across the `0.5` crossover, report the switching threshold and withhold a recommendation instead of picking a winner.

References: Ralph L. Keeney and Howard Raiffa, *Decisions with Multiple Objectives*; NASA Systems Engineering Handbook, *6.8 Decision Analysis*; UK Government Analysis Function, *An Introductory Guide to Multi-Criteria Decision Analysis (MCDA)*; Lianmin Zheng et al., *Judging LLM-as-a-Judge with MT-Bench and Chatbot Arena*.
