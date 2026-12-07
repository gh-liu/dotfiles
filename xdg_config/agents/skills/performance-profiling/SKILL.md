---
name: performance-profiling
description: Profile and optimize software latency, throughput, memory, or resource bottlenecks from reproducible measurements. Use when investigating slow paths, tail-latency spikes, high CPU or memory usage, or verifying a speedup, rather than for functional defects, speculative rewrites without a performance problem, or general code refactoring.
metadata:
  kind: practice
---

# Performance profiling

Locate the dominant bottleneck with representative measurements before changing code, because intuition and biased benchmarks routinely optimize work that barely moves end-to-end performance. Skip profiling when the cost is already proven negligible against the stated budget or no performance constraint applies.

## Anchor the target and theoretical ceiling

- Define a quantitative objective tied to a specific workload and percentile (such as p95/p99 latency, throughput, or peak memory)—never judge service latency by averages alone, because rare server tails compound across parallel fan-out requests.
- Check the Amdahl upper bound before optimizing: if a path takes 10% of wall time, eliminating it completely caps end-to-end speedup near 11%.
- Under concurrency, watch for Universal Scalability Law degradation where lock contention or coherency traffic causes throughput to drop as parallelism rises.

## Separate where wall time actually goes

- Distinguish **On-CPU time** (instructions, cache/memory stalls, branch misprediction) from **Off-CPU time** (I/O waits, lock blocking, run-queue saturation, GC pauses, timers); a CPU-only profiler misses Off-CPU bottlenecks and points you at the wrong hot path.
- Apply the **USE method** (Utilization, Saturation/queuing, Errors) across CPU, memory/GC, disk, network, and software pools or locks before assuming application logic is the bottleneck.
- When On-CPU time dominates, separate algorithmic or allocation waste from hardware stalls (memory-bound cache misses vs. core/branch execution limits) before attempting low-level tuning.

## Audit measurement validity before trusting numbers

- Always profile release-like builds with realistic input sizes and data distributions; debug builds and toy inputs distort inlining, allocation, and cache locality.
- Distinguish **open-loop** workloads (arrivals independent of server speed, like production traffic) from **closed-loop** clients, and guard against **coordinated omission** where a slow or paused server delays the load generator and hides queued tail latency.
- Control experimental bias: separate cold-start from steady-state warmup, prevent compiler dead-code elimination in microbenchmarks, alternate before/after runs to cancel thermal or background drift, and treat small shifts (< 3–5%) skeptically because binary layout or environment size can fabricate them.
- Re-measure the end-to-end path after any microbenchmark win—isolated microbenchmarks hide cache eviction, allocator contention, serialization, and downstream queues.

## Optimize by leverage and verify trade-offs

- Eliminate unnecessary work and I/O round-trips (algorithmic complexity, N+1 queries, redundant copies or allocations) before adding caches, concurrency, or micro-optimizations.
- Confirm functional equivalence and check secondary costs (memory footprint, tail latency, lock contention, maintainability) alongside the primary gain.
- Report before/after distributions (median, tail percentiles, spread, and sample count) together with workload parameters, build mode, and environment.

## Examples

**On-CPU profiler blind spot.** When p99 latency is 900ms and a CPU flame graph shows JSON parsing at 40% of samples, check wall-clock or Off-CPU traces first—if 780ms is spent blocked on a connection-pool mutex, rewriting the parser barely moves p99.

**Coordinated omission in load tests.** Sixteen closed-loop workers waiting for each response report a calm 45ms p99 during a 400ms GC pause because no new requests start while blocked; an open-loop arrival schedule measuring from intended send time exposes the real 440ms tail.

**Amdahl ceiling and layout noise.** Hand-unrolling a loop that accounts for 6% of request wall time caps end-to-end gain at 6.4%—within the noise band of binary layout and CPU frequency drift—so target the dominant I/O or allocation path instead.

References: Brendan Gregg, *Systems Performance*; Jeffrey Dean and Luiz André Barroso, *The Tail at Scale* (CACM 2013); Todd Mytkowicz et al., *Producing Wrong Data Without Doing Anything Obviously Wrong!* (ASPLOS 2009); Gil Tene, *How NOT to Measure Latency* (and Marc Brooker, *Open and Closed, Omission and Collapse*).
