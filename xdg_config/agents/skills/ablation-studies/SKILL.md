---
name: ablation-studies
description: Design or run a matched comparison to isolate a factor's effect. Use when a component, setting, input, or training choice can be removed or replaced to measure what changes, rather than when searching for the best overall configuration or verifying general correctness.
metadata:
  kind: practice
---

# Ablation studies

Isolate one factor's causal effect by comparing the full baseline against a matched variant with only that factor removed, disabled, or replaced on the same task. Skip ablation when tuning for the best overall configuration rather than attributing an effect to a single factor.

## Design the comparison

- Predict which outcome should change, on which inputs, and what observation would weaken the explanation; fix a primary metric, a minimum decision-changing difference, and pre-specified vs. exploratory checks before running.
- Hold implementation, inputs, initial state, and evaluation identical—never bundle unrelated preprocessing, heuristics, or tuning tweaks with the factor under test.
- Define failure accounting up front: score failures on the primary metric, report failure rates alongside secondary metrics like latency or cost instead of dropping failed runs, and set rerun rules for infrastructure faults.
- Match the intervention to the question:
  - **Required component:** Substitute a simpler mechanism behind the same interface when removal breaks the system.
  - **Trained model:** Disable the factor at evaluation to test reliance, or retrain without it under the same training and tuning budget to test learning.
  - **Compensating factors:** Run all four combinations—full, each factor removed alone, and both removed—to expose interaction effects.

## Run matched pairs

Verify that the baseline exercises the factor and the variant bypasses or replaces it on the same inputs, and confirm both still satisfy task requirements before interpreting speed or cost gains.

- **Stochastic runs:** Repeat across matched random seeds (and data splits or input orderings) with identical settings inside each pair.
- **Timing runs:** Alternate run order; reset caches and shared state for cold starts, or warm up each variant independently before steady-state timing.
- **Independent units:** Match repetition to the claim—for retraining, compute one paired difference per seed run rather than per example.

## Interpret and report

- Report both configurations' values, the difference's size and direction, reproduction conditions, and covered inputs; for design-only or blocked runs, report the plan and decision criteria without measured results.
- For noisy metrics, quantify uncertainty across independent pairs (such as a confidence interval for the mean difference) and test direction (vs. zero) separately from practical significance (vs. the decision threshold); for deterministic metrics, report exact paired differences and confirm unaffected controls stay unchanged.
- Do not treat non-significant results as proof of no effect without checking statistical power; pre-specify affected input slices before inspecting outcomes and label post-hoc slices exploratory.
- Treat unexpectedly large gains or regressions with skepticism (Twyman's law): audit instrumentation, data leakage, and variant routing before attributing the shift to the factor.

## Examples

**Does the cache reduce database reads?** Start both configurations with an empty cache and replay `A, A, B`, bypassing the cache only in the variant. Verify responses match, then compare reads per request: the second `A` should read less with caching, while the first `B` misses in both and acts as a control.

**Does the reranker improve retrieval quality?** Evaluate the fixed pipeline and a variant without the reranker on the same query set. Confirm latency and error rates stay acceptable, compute a confidence interval across paired per-query NDCG differences (or per-seed means if stochastic), and compare it against zero separately from the minimum deployment threshold.

References: Ron Kohavi, Diane Tang, and Ya Xu, *Trustworthy Online Controlled Experiments*; Paul R. Cohen, *Empirical Methods for Artificial Intelligence*; Zachary C. Lipton and Jacob Steinhardt, *Troubling Trends in Machine Learning Scholarship* (ACM Queue 2019); Xavier Bouthillier et al., *Accounting for Variance in Machine Learning Benchmarks* (MLSys 2021).
