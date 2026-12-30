# Model-assisted ratings

Use this checklist when a criterion in [decision analysis](../SKILL.md) requires judgment from a decision or language model rather than direct measurement.

## Evidence presentation

- Present every candidate in the same neutral structure with comparable detail, units, and evidence provenance.
- Strip candidate labels or persuasive framing when bias could skew judgment, and anchor each rating level to observable criteria.
- Keep model confidence separate from the candidate's score; high confidence in a middling score is not a higher score.

## Order and consistency checks

- For pairwise comparisons, run both orders (`A vs B` and `B vs A`). Flag inconsistent results as unresolved rather than averaging them away.
- Record the model name alongside every model-derived rating so the reader can audit its source.

## Call validation

- Verify every individual call's returned status, schema, and typed answer. A batch script that exits 0 can still contain failed, timed-out, missing, or out-of-range answers.
- Treat any missing, malformed, or out-of-scale answer as a failed rating and leave that cell blank.

## Privacy boundary

- Never send private code, credentials, or sensitive local evidence to an external model without explicit authorization. If authorization is missing, skip only the external model-rated cells, leave them blank, and continue independent checks.
