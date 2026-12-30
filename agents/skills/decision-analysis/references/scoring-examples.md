# Scoring examples

Worked cases for [decision analysis](../SKILL.md).

## Non-additive bottleneck with two criteria

A pipeline has two serial stages, parse throughput and write throughput. Improving write throughput from 0 to 1 adds no end-to-end throughput while parsing remains the bottleneck. Do not add weighted stage scores; report the interaction and measure end-to-end throughput directly.

## Unresolved candidate eligibility

Candidates A and B satisfy the latency budget, while Candidate C's latency under peak load is unmeasured. Report A and B's verified status and the missing peak-load evidence for C, and stop before ranking or recommending.

## Silent partial failure in a batch script

A script evaluates 6 criterion ratings and exits 0, but one model call returned `null` and another timed out. Treating missing entries as `0` fabricates a penalty. Leave those cells blank, report the failed calls, and skip totals and recommendations.
