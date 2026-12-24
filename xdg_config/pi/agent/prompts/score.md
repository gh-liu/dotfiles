---
description: Assess supplied options without edits and recommend only when the evidence supports a stable choice
argument-hint: "[candidate options]"
---

Score and compare: ${@:-the candidate options under discussion for the latest requirement or problem in the current session}

Strategy:
- Use the latest requirement, constraints and non-goals. If no candidates were supplied, ask for them and stop. Never invent candidates.
- Check eligibility against available contracts and measurements. Exclude proven violations with reasons. If any remaining candidate's eligibility is uncertain, report the missing evidence and stop. If fewer than two qualify, report their status and stop without a winner.
- Before scoring, define distinct criteria and common 0–1 value scales. Specify units, endpoints and how intermediate values map to scores. Higher is better. Avoid counting the same benefit twice.
- Check whether the value of improving one criterion depends on another, even with only two criteria (e.g., bottlenecks or complementary capabilities). Also check whether a third criterion changes the trade-off between two others. If additivity is unsupported, explain why and withhold totals, rankings and recommendations. Suggest a directly measurable outcome where possible.
- Use agreed weights with the scales they refer to. Otherwise propose weights summing to 1 based on how much each full 0-to-1 improvement matters to the user. Label assumptions. If priorities cannot support a trade-off or agreed weights conflict with the scales, state what needs resolving and withhold totals, rankings and recommendations.
- Map measurements through the scales. For judgment, present comparable evidence in the same neutral format and ask the decision model for an anchored rating per candidate. Keep confidence separate. If using pairwise judgments, reverse the order and flag inconsistent results. Verify each call's returned status and typed answer; a completed script can contain failed calls.

Output:
- Show each criterion's scale, weight, evidence, score and model name where used. Leave unsupported or conflicting ratings blank. If required evidence or a required model is unavailable, or a scoring call fails or yields a missing or invalid answer, skip totals, ranking and recommendation.
- With complete inputs and a defensible additive model, compute each sum of weight × score in code. Test plausible alternative weights and uncertain ratings consistent with the evidence. Keep scales fixed and weights normalized.
- Show what changes the lead. If the leader varies or stability cannot be established, report the scenarios or evidence gap and withhold a recommendation. Otherwise recommend the unique leader or report tied leaders together.

Boundary: Read-only. Leave the final choice to the user. Do not implement an option or send private evidence to an external model without authorization.
