# Skill description lint — Jev baseline

Snapshot: `13c04310`, 18 self-maintained skills, Pi 1.10.0, Node 26.13.1, `magpie-systemone/typesafe/jev-latest`. Both online commands completed and exited **1** (lint violations). See [usage and thresholds](../../xdg_config/agents/skills/README.md#semantic-lint).

This is one run, not a passing fixture. The model alias can change. These are model judgments of description/body agreement, not measured Pi routing accuracy. Never substitute the baseline for a fresh evaluation.

## Fit — 16 of 18 failed

11 missed alignment, 0 exceeded overpromise risk and 14 exceeded omission risk. Counts overlap. Each probability is a separate judgment; they need not sum to one.

| Skill | Aligned | Overpromise | Omission | Result |
| --- | ---: | ---: | ---: | --- |
| `ablation-study` | 100% | 5% | 18% | omission |
| `acceptance-criteria` | 94% | 7% | 23% | aligned, omission |
| `adr-management` | 78% | 10% | 24% | aligned, omission |
| `behavior-testing` | 99% | 7% | 18% | omission |
| `code-and-design-review` | 95% | 6% | 15% | aligned |
| `code-reading` | 95% | 10% | 23% | aligned, omission |
| `code-structuring` | 98% | 7% | 15% | Pass |
| `domain-driven-design` | 98% | 9% | 24% | omission |
| `failure-diagnosis` | 98% | 6% | 17% | omission |
| `gemini-decisions` | 97% | 8% | 13% | aligned |
| `git-commit` | 100% | 9% | 17% | omission |
| `performance-profiling` | 100% | 4% | 14% | Pass |
| `problem-clarification` | 96% | 6% | 21% | aligned, omission |
| `problem-stating` | 89% | 8% | 27% | aligned, omission |
| `solution-exploration` | 96% | 6% | 18% | aligned, omission |
| `technical-writing` | 85% | 10% | 17% | aligned, omission |
| `verifier-building` | 97% | 9% | 26% | aligned, omission |
| `visual-explanation` | 88% | 8% | 22% | aligned, omission |

## Mismatch — 9 of 306 failed

Only failing pairs are shown. The first column supplies the **body** and the second supplies the **foreign description**. The reverse direction is a separate evaluation.

| Body | Description | Aligned | Partial | Unrelated |
| --- | --- | ---: | ---: | ---: |
| `problem-stating` | `problem-clarification` | 87% | 12% | 1% |
| `code-reading` | `failure-diagnosis` | 86% | 13% | 1% |
| `problem-clarification` | `acceptance-criteria` | 75% | 24% | 1% |
| `solution-exploration` | `code-and-design-review` | 70% | 27% | 3% |
| `domain-driven-design` | `problem-clarification` | 69% | 27% | 4% |
| `problem-stating` | `code-and-design-review` | 59% | 34% | 7% |
| `problem-stating` | `technical-writing` | 50% | 35% | 15% |
| `failure-diagnosis` | `ablation-study` | 48% | 47% | 5% |
| `gemini-decisions` | `behavior-testing` | 43% | 41% | 16% |

Start manual review with `problem-stating`: three foreign descriptions matched its body. Check whether the trigger distinguishes expressing an established problem from discovering requirements. A narrow margin such as 48% versus 47% still fails the gate, but it is weak evidence for changing a skill on its own.

## Coverage calibration

The original snapshot above used a yes/no omission question with a 15% ceiling. It predates both the skill edits and the four-way coverage question. Do not compare its raw omission scores directly with P(missing).

We compared the old gate with the new 10% gate on the same updated skill bodies using `magpie-systemone/typesafe/jev-latest`. The other two questions were unchanged. We fixed the candidate before scoring 12 new description pairs on the same bodies. Each pair contains a description intended to cover the task and a narrower one that omits a use case. Results below use the median of three randomized rounds per description for **coverage alone**. The CLI still runs once per skill.

| Check | Old: binary ≤ 15% | New: P(missing) ≤ 10% |
| --- | ---: | ---: |
| Current descriptions accepted | 18/18 | 18/18 |
| Rewritten descriptions accepted (development) | 13/18 | 17/18 |
| Descriptions with one use removed flagged (development) | 13/18 | 12/18 |
| Rewrites with a supporting detail added accepted (development) | 9/18 | 15/18 |
| Complete descriptions accepted (held out) | 5/12 | 9/12 |
| Omitted uses flagged (held out) | 12/12 | 11/12 |
| Both members of a pair judged correctly (held out) | 5/12 | 8/12 |

The new gate rejected fewer adequate summaries but missed an omission. A description about writing and maintaining ADRs omitted consulting existing decisions; Jev assigned P(missing) = 6% (median), versus 10% for its complete counterpart. Check that task explicitly when changing ADR guidance. A separate probe using a concrete user request caught this omission but missed a documentation task and would require maintained task lists.

These are hand-authored examples, not independent labels or measured routing accuracy. Even identical input can cross the cutoff: one of 54 new-gate evaluations of current descriptions exceeded 10%. Judge disputed results against the actual use cases, not against a target score alone.
