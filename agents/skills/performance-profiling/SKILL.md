---
name: performance-profiling
description: Diagnose system or application performance bottlenecks under a representative workload. Use when characterizing load, checking resource or thread-state waits, profiling On-CPU and Off-CPU time, auditing benchmark validity, or estimating speedup limits. Skip proving that a fix improved performance.
metadata:
  kind: practice
---

# Performance profiling

Locate the dominant bottleneck with representative measurements before changing code. Intuition, streetlight tool-picking, and biased benchmarks routinely point at work that barely moves end-to-end performance. Skip profiling when the cost is already proven negligible against the stated budget or no performance constraint applies.

## Anchor the target and stopping condition

- Define the problem statement, workload, and metric that matters (such as p99 latency, throughput, or peak memory) before choosing tools. If no target is agreed, measure the baseline and report the current cost.
- Set a time or method budget for each hypothesis so investigations pivot instead of turning into open-ended fishing expeditions; switch methodologies (problem statement, workload characterization, USE, CPU profile, Off-CPU, time division) before digging deeper into one dead end.
- For serial work with unchanged remaining costs, use Amdahl's law to bound the speedup of that same workload. For tail latency, trace slow requests and their queueing delays; aggregate time shares cannot bound percentile gains.
- Under concurrency, watch for Universal Scalability Law degradation where lock contention or coherency traffic lowers throughput as parallelism rises.

## Characterize the workload and localize

- Start with existing telemetry—metrics, request traces, logs, and continuous profiles—to localize slow endpoints, dependencies, and saturated resources before running a synthetic local profile. Do not equate an all-green dashboard with a healthy workload or a single red metric with the cause.
- Characterize the load along four questions before blaming code: who causes it (client, tenant, PID, IP), why it is called (code path, stack trace, flame graph), what it is (rate, IOPS, payload size, request type), and how it changes over time (bursts, periodicity, drift).
- Follow the diagnostic funnel: use telemetry to choose the path, aggregated profiles to rank dominant cost sites over a window, and execution traces to reconstruct event order and transient stalls.

## Separate where wall time actually goes

- Use Thread State Analysis (TSA) to divide each relevant thread's time across exclusive states and investigate from largest to smallest: **Executing** (On-CPU user, kernel, or lock spinning), **Runnable** (run-queue saturation or scheduling limits), **Anonymous paging** (swapping waiting for memory residency), **Sleeping** (I/O, page-ins, or timers), **Lock** (synchronization waits), and **Idle** (insufficient load).
- Pair **On-CPU profiling** (instructions, cache stalls, branch misprediction, allocator or GC CPU work) with **Off-CPU analysis** (scheduler-level blocking stacks for I/O, locks, paging, and waits) so CPU-only flame graphs do not hide wait bottlenecks.
- Use aggregated profiles to rank costs over a time window; use event-timeline traces or flight-recorder snapshots when diagnosing transient tail spikes, scheduler contention, GC pauses, or cross-task ordering that averages hide.
- Check utilization, saturation, and errors (the USE method) for physical and software resources on the measured path (CPU, memory, disk, network, connection pools, cgroup limits). Investigate recoverable errors and retries because they degrade latency silently.
- Separate live or retained heap growth from cumulative allocation rate. Short-lived allocation churn can hurt CPU, throughput, and tail latency even when the live heap stays flat; do not treat high resident memory as a leak unless retained memory grows without bound or causes measurable pressure.
- When On-CPU time dominates, separate algorithmic or allocation waste from hardware stalls (memory cache misses vs. core execution limits) before naming a low-level cause.
- Inspect active and blocked task counts alongside lock contention. Unbounded fan-out and tasks parked on unclosed channels or untimed calls can leak memory and connections without appearing in CPU profiles.

## Audit measurement validity before trusting numbers

- Practice active benchmarking: while a benchmark runs in steady state, inspect all involved components with resource and profiling tools to identify the true limiter and explain why the result is `X` rather than `2X`, rather than only reporting summary numbers.
- Profile release-like builds with realistic input sizes and data distributions; debug builds and toy inputs distort inlining, allocation, and cache locality.
- Match the load model to production. Closed-loop clients wait for responses, which hides arrivals during a stall (coordinated omission). For independent arrivals, compare scheduled, started, dropped, and completed requests; a saturated generator can hide queueing delays even in an open-loop test.
- Separate cold starts from steady state. Prevent dead-code elimination in microbenchmarks and alternate run order to reduce drift.
- Cross-check steady-state concurrency, throughput, and mean latency with Little's Law (`L = λW`). Large disagreements expose mismatched measurement boundaries, dropped work, or non-steady-state distortion.
- Compare a measured difference against run-to-run variation before treating it as a real cost, and check sensitivity to binary layout and environment before attributing small shifts to one site.
- Treat unexpectedly large gains or regressions with skepticism (Twyman's law): audit instrumentation, caching, dead-code elimination, and routing before attributing the shift to a single factor.
- Re-measure the end-to-end path after any microbenchmark finding; isolated benchmarks hide cache eviction, allocator contention, serialization, and downstream queues.

## Report the bottleneck, not the fix

- Name the dominant cost, the workload that exposed it, the limiting factor confirmed during measurement, and evidence that other sites are smaller. Avoid random-change tuning or prescribing caches, concurrency limits, deadlines, hedging, or code changes inside this skill.
- If a later change claims a gain, specify which measurement must be repeated under the same workload and limiting checks.
- Report latency distributions (median, tail percentiles, spread, sample count), throughput, error rates, and per-operation resource counts (allocations, bytes, query counts), together with workload parameters, build mode, and environment.

## Examples

**On-CPU profiler blind spot.** When p99 latency is 900 ms and a CPU flame graph shows JSON parsing at 40% of samples, check TSA states or Off-CPU stacks first—if 780 ms is spent in Lock waiting on a connection-pool mutex, rewriting the parser barely moves p99.

**Active benchmarking.** A file-system benchmark plateaus at half the expected throughput. Checking thread activity and USE metrics *during* the run shows one CPU core at 100% while disks sit at 15% utilization, revealing a single-threaded generator rather than a storage bottleneck.

**Coordinated omission.** During a 400 ms pause, blocked closed-loop workers submit no new requests. To measure the delays that arrivals during the pause would experience, schedule requests independently and measure latency from each intended send time.

**Check the denominator.** Of 100 requests, 98 take 90 ms and two take 590 ms. Removing 500 ms of serial work from each slow request cuts total time by 10%: mean latency falls from 100 to 90 ms (1.11×), while nearest-rank p99 falls from 590 to 90 ms (6.56×). That bound explains the current cost; it does not prove a later change achieved it.

References: Brendan Gregg, *Systems Performance*; John D. C. Little, *A Proof for the Queuing Formula: L = λW*; Jeffrey Dean and Luiz André Barroso, *The Tail at Scale*; Todd Mytkowicz et al., *Producing Wrong Data Without Doing Anything Obviously Wrong!*; Gil Tene, *How NOT to Measure Latency*.
