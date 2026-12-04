---
name: ablation-studies
description: Design or run a matched comparison to isolate a factor's effect. Use when a component, setting, input, or training choice can be removed or replaced to measure what changes, rather than when searching for the best overall configuration or verifying general correctness.
metadata:
  kind: practice
---

# Ablation studies

Isolate an individual factor's causal effect by comparing the full system as a baseline against a matched variant with that factor removed, disabled, or replaced on the same task. Skip ablation when the goal is tuning for the best overall configuration rather than attributing an effect to one factor.

## Design the comparison

- Predict which outcome should change, on which inputs, and what observation would weaken the explanation.
- Choose a primary metric that distinguishes competing explanations, set the smallest numerical difference that would change the decision, and separate pre-specified checks from exploratory findings when testing multiple factors or metrics.
- Keep the rest of the implementation, inputs, initial state, and evaluation identical—never bundle unrelated preprocessing, heuristics, or tuning tweaks with the factor under test.
- Decide how failures count before running: score system failures by the task metric, report their rate (for example, a timeout counts as a missed deadline), never drop failed runs when comparing secondary metrics like latency or cost without showing failure rates alongside, and define the rerun rule for infrastructure failures.
- Choose the intervention that answers the question:
  - **Required component:** If removal breaks the system, substitute a simpler mechanism with the same interface; the comparison measures the difference between mechanisms.
  - **Trained model:** Disable the factor during evaluation to test reliance, or retrain without it under the same training budget to test learning without it. State fixed hyperparameters and give both variants comparable tuning budgets if tuned.
  - **Compensating factors:** Test four configurations—full system, each factor removed alone, and both removed together—to measure their combined effect.

## Run matched pairs

Verify that the baseline exercises the factor and the variant bypasses or replaces it on the same examples. Before interpreting a speedup or cost drop, confirm both still meet task requirements.

- **Stochastic runs:** Repeat across matched random seeds—and dominant nuisance sources such as data splits or input ordering when applicable—using identical settings within each pair.
- **Timing measurements:** Alternate run order. For cold starts, reset caches and shared state before each run; for steady state, start from equivalent state and warm up each configuration independently with the same procedure before timing.
- **Independent repeats:** Match the unit of repetition to the claim. For retraining, compute the metric over the examples in each run, then record one difference per seed pair, not one per example.

## Interpret and report

- Report both configurations' measured values, the size and direction of the difference, the conditions needed to reproduce it, and the inputs and configurations the conclusion covers. For design-only work or an experiment you could not run, report the plan and decision criteria without measured results.
- **Stochastic or noisy metrics:** Quantify uncertainty across independent pairs, such as a confidence interval for the mean difference. Compare it against zero for direction and separately against the predefined threshold for practical importance (2–8 ms saved supports a speedup but leaves a 5 ms target uncertain).
- **Deterministic metrics:** Report the exact paired difference and verify that control cases unaffected by the factor stay unchanged.
- **Non-significant or diluted results:** Do not treat a non-significant result as proof of no effect without checking statistical power. When the factor only affects a subset of inputs, define that impacted slice by its trigger condition before inspecting outcomes to avoid diluting the signal; mark any post-hoc slice as exploratory.
- **Unexpectedly large shifts:** Treat surprisingly large gains or regressions with skepticism (Twyman's law): audit instrumentation, data leakage, and variant routing for measurement bugs before concluding the factor caused the shift.

## Examples

**Does the cache reduce database reads?** Start both configurations with an empty cache and replay `A, A, B`, bypassing the cache only in the variant. Verify that responses match, then compare reads per request. If hits explain the reduction, the second `A` should need fewer reads with caching. The first `B` should miss even with caching, so it serves as a control.

**Does the reranker improve retrieval quality?** Evaluate the fixed pipeline and a variant with the reranker disabled on the same query set. Verify that latency and error rates remain acceptable, compute a confidence interval across paired per-query NDCG differences (or per-seed run means if the pipeline is stochastic), and compare it against zero separately from the minimum gain required to justify deployment.

References: Ron Kohavi, Diane Tang, and Ya Xu, *Trustworthy Online Controlled Experiments*; Paul R. Cohen, *Empirical Methods for Artificial Intelligence*; Zachary C. Lipton and Jacob Steinhardt, *Troubling Trends in Machine Learning Scholarship* (ACM Queue 2019); Xavier Bouthillier et al., *Accounting for Variance in Machine Learning Benchmarks* (MLSys 2021).
