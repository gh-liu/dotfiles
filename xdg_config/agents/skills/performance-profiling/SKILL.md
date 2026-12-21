---
name: performance-profiling
description: Locate performance bottlenecks and validate optimizations under representative workloads. Use when profiling CPU and wait time, assessing benchmark validity, estimating speedup limits or measuring end-to-end latency, throughput and resource costs.
metadata:
  kind: practice
---

# Performance profiling

Locate the dominant bottleneck with representative measurements before changing code, because intuition and biased benchmarks routinely optimize work that barely moves end-to-end performance. Skip profiling when the cost is already proven negligible against the stated budget or no performance constraint applies.

## Anchor the target and theoretical ceiling

- Identify the workload and the metric that matters, such as p99 latency, throughput, or peak memory. If no target is agreed, measure the baseline and report the change without inventing a pass threshold.
- For serial work with unchanged remaining costs, use Amdahl's law to bound the speedup of that same workload. For tail latency, trace slow requests and their queueing delays. Aggregate time shares cannot bound percentile gains.
- Under concurrency, watch for Universal Scalability Law degradation where lock contention or coherency traffic lowers throughput as parallelism rises.

## Localize before profiling

- Start with existing telemetry—metrics, request traces, logs, and production or continuous profiles—to localize slow endpoints, dependencies, resource saturation, and representative workloads before running a synthetic local profile.
- Follow the diagnostic funnel: use telemetry to choose the path, aggregated profiles to rank dominant cost sites over a window, execution traces to reconstruct event order and transient stalls, then benchmarks and production-like load tests to validate the change.

## Separate where wall time actually goes

- Separate **On-CPU time** (instructions, cache stalls, branch misprediction, allocator or GC CPU work) from **Off-CPU time** (I/O waits, lock blocking, run-queue saturation, GC pauses, timers). A CPU-only profiler misses Off-CPU bottlenecks and points at the wrong hot path.
- Use aggregated profiles to rank costs over a time window; use event-timeline traces or flight-recorder snapshots when diagnosing transient tail spikes, scheduler contention, GC pauses, or cross-task ordering that averages can hide.
- Separate live or retained heap growth from cumulative allocation rate. Short-lived allocation churn can hurt CPU, throughput, and tail latency even when the live heap stays flat. Do not treat high resident memory as a leak unless retained memory grows without bound or allocation pressure causes measurable runtime cost.
- Check utilization, saturation, and errors (the USE method) for resources on the measured path, such as CPU, memory, disk, network, or connection pools.
- When On-CPU time dominates, separate algorithmic or allocation waste from hardware stalls (memory cache misses vs. core execution limits) before low-level tuning.

## Audit measurement validity before trusting numbers

- Profile release-like builds with realistic input sizes and data distributions. Debug builds and toy inputs distort inlining, allocation, and cache locality.
- Match the load model to production. Closed-loop clients wait for responses, which can hide arrivals during a stall (coordinated omission). For independent arrivals, compare scheduled, started, dropped and completed requests. A saturated generator can hide queueing delays even in an open-loop test.
- Separate cold starts from steady state. Prevent dead-code elimination in microbenchmarks and alternate run order to reduce drift.
- Cross-check steady-state concurrency, throughput, and mean latency with Little's Law (`L = λW`). Large disagreements expose mismatched measurement boundaries, dropped work, or non-steady-state distortion before you optimize.
- Compare the measured effect against run-to-run variation and the gain needed to change the decision. Check sensitivity to binary layout and environment before attributing small shifts to the change.
- Re-measure the end-to-end path after any microbenchmark win. Isolated benchmarks hide cache eviction, allocator contention, serialization, and downstream queues.

## Optimize by leverage and verify trade-offs

- Eliminate unnecessary work and I/O cost (algorithmic complexity, slow queries or missing indexes, N+1 queries, batched round-trips, redundant copies or allocations) before adding caches, concurrency, or micro-optimizations. Reuse connections through pools bounded to the downstream service's capacity.
- Inspect active and blocked task counts alongside lock contention: unbounded fan-out and tasks permanently parked on unclosed channels or untimed calls can leak memory and connections without appearing in CPU profiles. Bound concurrent work with a worker limit, semaphore, or equivalent admission control, and give every blocking task a cancellation or deadline path.
- Enforce cancellation or deadlines on all external calls and blocking tasks. For tail-latency mitigation such as hedged or replicated requests, additionally require idempotency and cap retry or hedge rate so extra attempts cannot amplify overload.
- Reserve heap-escape removal, buffer pooling, and data-layout packing for hot paths or high-cardinality types proven dominant by allocation or heap profiles; do not chase zero allocations in cold code.
- Confirm functional equivalence and check secondary costs (memory footprint, tail latency, lock contention, maintainability) alongside the primary gain.
- Report before/after latency distributions (median, tail percentiles, spread, sample count), throughput, error rates, and per-operation resource counts such as allocations, bytes, or query counts, together with workload parameters, build mode, and environment. Hold workload parameters, configuration, and unrelated code constant for each comparison.

## Examples

**On-CPU profiler blind spot.** When p99 latency is 900ms and a CPU flame graph shows JSON parsing at 40% of samples, check wall-clock or Off-CPU traces first—if 780ms is spent blocked on a connection-pool mutex, rewriting the parser barely moves p99.

**Coordinated omission.** During a 400ms pause, blocked closed-loop workers submit no new requests. To measure the delays that arrivals during the pause would experience, schedule requests independently and measure latency from each intended send time.

**Check the denominator.** Of 100 requests, 98 take 90 ms and two take 590 ms. Removing 500 ms of serial work from each slow request cuts total time by 10%. Mean latency falls from 100 to 90 ms (1.11× speedup), while nearest-rank p99 falls from 590 to 90 ms (6.56×).

References: Brendan Gregg, *Systems Performance*; John D. C. Little, *A Proof for the Queuing Formula: L = λW* (Operations Research 1961); Jeffrey Dean and Luiz André Barroso, *The Tail at Scale* (CACM 2013); Todd Mytkowicz et al., *Producing Wrong Data Without Doing Anything Obviously Wrong!* (ASPLOS 2009); Gil Tene, *How NOT to Measure Latency* (and Marc Brooker, *Open and Closed, Omission and Collapse*); Grafana Labs, *Open and Closed Models*.
