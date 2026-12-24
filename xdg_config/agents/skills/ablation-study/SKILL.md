---
name: ablation-study
description: Judge a causal conclusion with a controlled ablation study. Use when isolating one factor's effect with matched baseline comparisons, testing interactions, quantifying uncertainty in paired runs, or finding the minimal set of necessary edits. Skip implementing the change under test.
metadata:
  kind: practice
---

# Ablation study

Isolate one factor's causal effect by comparing the full baseline against a matched variant with only that factor removed, disabled, or replaced on the same task. Skip ablation when tuning for the best overall configuration rather than attributing an effect to a single factor.

## Design the comparison

- Predict which outcome should change, on which inputs, and what result would weaken the explanation.
- Choose the primary metric and label exploratory checks before running. Use an agreed minimum decision-changing difference when available. If none is established, report the effect as measured.
- Hold implementation, inputs, initial state, and evaluation identical. Never bundle unrelated preprocessing, heuristics, or tuning tweaks with the factor under test.
- Define failure accounting up front. Score failed runs on the primary metric and report failure rates alongside latency or cost instead of dropping them, with explicit rerun rules for infrastructure faults.
- Match the intervention to the question:
  - **Required component:** Substitute a simpler mechanism behind the same interface when removal breaks the system.
  - **Trained model:** Disable the factor at evaluation to test reliance, or retrain without it under the same training and tuning budget to test learning.
  - **Interactions:** Measure both factors together, each alone, and neither. On the chosen metric scale, compare the effect of one factor with and without the other.
  - **Change-set pruning:** Check the original failure on the pre-change baseline. In an isolated copy, remove logical edits from the passing patch. Test coupled edits together and recheck the final combination. Report the scope of the search before claiming minimality.

## Run matched pairs

Verify that the baseline exercises the factor and the variant bypasses or replaces it on the same inputs, and confirm both still satisfy task requirements before interpreting speed or cost gains.

- **Stochastic runs:** Repeat across matched random seeds (and data splits or input orderings) with identical settings inside each pair.
- **Timing runs:** Alternate run order; reset caches and shared state for cold starts, or warm up each variant independently before steady-state timing.
- **Independent units:** Pair at the level the claim generalizes over. For retraining, compare per-seed results. For generalization across tasks, aggregate repeats within each task before comparing tasks.

## Interpret and report

- Report both configurations’ measured values, paired differences, reproduction conditions and covered inputs. For blocked or design-only runs, report the plan and decision criteria without results.
- Limit attribution to the tested configuration. Removing a factor from one system cannot establish what adding it to a different system would do.
- For noisy metrics, quantify uncertainty across independent pairs (such as a confidence interval for the mean difference). Assess direction against zero and practical significance against any agreed decision threshold separately.
- For deterministic metrics, report exact paired differences and confirm that unaffected controls stay unchanged.
- Do not treat non-significant results as proof of no effect without checking statistical power.
- Pre-specify affected input slices before inspecting outcomes and label post-hoc slices exploratory.
- Treat unexpectedly large gains or regressions with skepticism (Twyman's law). Audit instrumentation, data leakage, and variant routing before attributing the shift to the factor.

## Examples

**Does the cache reduce database reads?** Start both configurations with an empty cache and replay `A, A, B`, bypassing the cache only in the variant. Verify responses match, then compare reads per request: the second `A` should read less with caching, while the first `B` misses in both and acts as a control.

**Does the reranker improve retrieval quality?** Evaluate the fixed pipeline and a variant without the reranker on the same query set. Confirm latency and error rates stay acceptable, compute a confidence interval across paired per-query NDCG differences (or per-seed means if stochastic), and compare it against zero separately from the minimum deployment threshold.

**Can two edits be removed together?** A writer and reader both switch formats. Reverting either alone breaks the round trip. Revert both while keeping the rest of the fix. If the regression and compatibility tests pass, neither format edit is needed for those cases. Single deletions cannot establish a globally smallest patch.

References: Ron Kohavi, Diane Tang, and Ya Xu, *Trustworthy Online Controlled Experiments*; Paul R. Cohen, *Empirical Methods for Artificial Intelligence*; Zachary C. Lipton and Jacob Steinhardt, *Troubling Trends in Machine Learning Scholarship* (ACM Queue 2019); Xavier Bouthillier et al., *Accounting for Variance in Machine Learning Benchmarks* (MLSys 2021); NIST/SEMATECH, *Confidence Intervals for Differences Between Means*.
