---
name: performance-profiling
description: Diagnose system or application performance bottlenecks and compare performance measurements under a representative workload. Use when characterizing load, checking resource or thread-state waits, profiling On-CPU and Off-CPU time, auditing benchmark or before/after comparability, or estimating speedup limits. Skip formal requirement sign-off.
metadata:
  kind: practice
  uses: problem-definition
---

# Performance profiling

Locate the dominant bottleneck and validate measurement comparability under representative workloads before claiming a cause or speedup. Intuition, streetlight tool-picking, and biased benchmarks routinely point at work that barely moves end-to-end performance. Skip profiling when the cost is already proven negligible against an agreed budget, except when baseline exploration is explicitly requested.

## Establish the symptom, workload, and stopping condition

- Define the observed symptom, comparison baseline or expected target (such as p99 latency, throughput, or peak memory), affected callers, time window, and workload before choosing tools. When no target is agreed and baseline exploration is requested, measure and report the current cost.
- Set a budget per hypothesis and switch methodologies (problem statement, workload characterization, USE, CPU profile, Off-CPU, time division) before digging deeper into one dead end. Stop when the diagnostic goal is met, evidence shows negligible impact, the budget is exhausted, or required observability is missing—reporting unresolved hypotheses instead of guessing.

## Characterize the workload and choose evidence

- Start with existing telemetry—metrics, request traces, logs, and continuous profiles—to localize slow endpoints, dependencies, and saturated resources before running a synthetic local profile. Do not equate an all-green dashboard with a healthy workload or a single red metric with the cause.
- Characterize the load along four questions before blaming code: who causes it (client, tenant, PID, IP), why it is called (code path, stack trace, flame graph), what it is (rate, IOPS, payload size, request type), and how it changes over time (bursts, periodicity, drift).
- Choose the diagnostic artifact by the question: use aggregated profiles to rank dominant cost sites over a window, and event-timeline traces or flight-recorder snapshots to diagnose transient tail spikes, scheduler contention, GC pauses, or cross-task ordering that averages hide.

## Validate measurement conditions

- Practice active benchmarking: while a benchmark runs in steady state, inspect all involved components with resource and profiling tools to identify the true limiter and explain why the result is `X` rather than `2X`, rather than only reporting summary numbers.
- Profile release-like builds with realistic input sizes and data distributions; debug builds and toy inputs distort inlining, allocation, and cache locality.
- Match the load model to production. Closed-loop clients wait for responses, which can hide arrivals during a stall (coordinated omission) when the target workload has independent arrivals. For independent arrivals, compare scheduled, started, dropped, and completed requests; a saturated generator can hide queueing delays even in an open-loop test.
- Separate cold starts from steady state. Prevent dead-code elimination in microbenchmarks and alternate run order to reduce drift.
- Cross-check steady-state concurrency, throughput, and mean latency with Little's Law (`L = λW`). Large disagreements expose mismatched measurement boundaries, dropped work, or non-steady-state distortion.
- In before/after comparisons, hold workload, build mode, environment, and measurement boundaries fixed, and report failed or timed-out runs alongside latency and throughput rather than dropping them. Compare differences against run-to-run variation; to claim no material difference, pre-specify the acceptable margin and support it with an interval or equivalence check rather than a non-significant p-value alone.
- Treat unexpectedly large gains or regressions with skepticism (Twyman's law): audit instrumentation, caching, dead-code elimination, and routing before attributing the shift to a single factor. Re-measure the end-to-end path after any microbenchmark finding.

## Locate the limiting resource or thread state

- Inventory potentially relevant physical and software resources on the path (CPU, memory, disk, network, connection pools, cgroup limits), then check utilization, saturation, and errors (the USE method). Investigate recoverable errors and retries because they degrade latency silently.
- Use Thread State Analysis (TSA) to divide each relevant thread's time by primary wait reason and investigate from largest to smallest: **Executing** (On-CPU user, kernel, or lock spinning), **Runnable** (run-queue saturation or scheduling limits), **Anonymous paging** (waiting for swapped-out memory residency), **Lock** (synchronization waits), **Idle** (waiting for work), and **Sleeping** (remaining waits such as I/O, file page-ins, or timers).
- Pair **On-CPU profiling** (instructions, cache stalls, branch misprediction, allocator or GC CPU work) with **Off-CPU analysis** (scheduler-level blocking stacks plus runnable/run-queue latency events) so neither waits nor CPU starvation stay hidden.
- Separate live or retained heap growth from cumulative allocation rate. Short-lived allocation churn can hurt CPU, throughput, and tail latency even when the live heap stays flat; do not treat high resident memory as a leak unless retained memory grows without bound or causes measurable pressure.
- When On-CPU time dominates, separate algorithmic or allocation waste from hardware stalls (memory cache misses vs. core execution limits) before naming a low-level cause. Inspect active and blocked task counts alongside lock contention to catch unbounded fan-out or parked tasks invisible to CPU profiles.

## Estimate impact and report uncertainty

- After gathering measurements, use Amdahl's law to bound speedup for serial work with unchanged remaining costs. For tail latency, trace slow requests and their queueing delays; aggregate time shares cannot bound percentile gains. With throughput across multiple concurrency levels, investigate saturation or retrograde scaling with direct contention or coherency evidence rather than guessing from curve shape alone.
- Name the dominant cost (or list unresolved candidate limiters), the workload that exposed it, the limiting factor confirmed during measurement, and evidence that other sites are smaller. When stopping without confirmation, state the remaining hypotheses and the next observation that would distinguish them. Avoid random-change tuning or prescribing code fixes inside this skill.
- Report latency distributions (median, tail percentiles, spread, sample count), throughput, error/timeout rates, and per-operation resource counts (allocations, bytes, query counts), together with workload parameters, build mode, and environment.

## Examples

**On-CPU profiler blind spot.** When p99 latency is 900 ms and a CPU flame graph shows JSON parsing at 40% of samples, inspect correlated request timelines and Off-CPU/runnable states first—if 780 ms on the slow request is spent waiting on a connection-pool mutex, rewriting the parser barely moves p99.

**Active benchmarking.** A file-system benchmark plateaus at half the expected throughput while one CPU core sits at 100% and disks at 15% utilization. Sampling attributes the saturated core to the generator's request loop, and adding a second independent generator increases throughput while storage still has headroom, confirming a generator-side limit.

**Coordinated omission.** During a 400 ms pause, blocked closed-loop workers submit no new requests. When the real workload has independent arrivals, schedule requests independently and measure latency from each intended send time.

**Check the denominator.** Of 100 requests, 98 take 90 ms and two take 590 ms. Removing 500 ms of serial work from each slow request cuts total time by 10%: mean latency falls from 100 to 90 ms (1.11×), while nearest-rank p99 falls from 590 to 90 ms (6.56×). That bound explains the current cost; it does not prove a later change achieved it.

References: Brendan Gregg, *Systems Performance*; John D. C. Little, *A Proof for the Queuing Formula: L = λW*; Jeffrey Dean and Luiz André Barroso, *The Tail at Scale*; Todd Mytkowicz et al., *Producing Wrong Data Without Doing Anything Obviously Wrong!*; Gil Tene, *How NOT to Measure Latency*.
