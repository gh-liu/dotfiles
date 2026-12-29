# Scoring examples

Worked cases for [decision analysis](../SKILL.md).

## Unstable lead across plausible weights

Option A scores `(1.0, 0.0)` and Option B scores `(0.0, 1.0)` on two criteria. At weights `(0.6, 0.4)` A leads (`0.6` vs `0.4`); at `(0.4, 0.6)` B leads (`0.4` vs `0.6`). Because both weightings fit the stated priorities, report the `0.5` crossover point and withhold a recommendation.

## Non-additive bottleneck with two criteria

A pipeline has two serial stages, parse throughput and write throughput. Improving write throughput from 0 to 1 adds no end-to-end throughput while parsing remains the bottleneck. Do not add weighted stage scores; report the interaction and measure end-to-end throughput directly.

## Unresolved candidate eligibility

Candidates A and B satisfy the latency budget, while Candidate C's latency under peak load is unmeasured. Report A and B's verified status and the missing peak-load evidence for C, and stop before ranking or recommending.

## Silent partial failure in a batch script

A script evaluates 6 criterion ratings and exits 0, but one model call returned `null` and another timed out. Treating missing entries as `0` fabricates a penalty. Leave those cells blank, report the failed calls, and skip totals and recommendations.
