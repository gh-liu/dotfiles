# Profiling checklists

Detailed measurement-validity checks and thread-state definitions supporting [performance profiling](../SKILL.md).

## Measurement validity checklist

- **Cold starts vs. steady state:** Separate warm-up from steady-state windows. In microbenchmarks, prevent dead-code elimination (consume computed results) and alternate run order to cancel thermal, cache, or background drift.
- **Load model & coordinated omission:** Closed-loop clients wait for each response, which hides arrivals that would have queued during a stall when the real workload has independent arrivals. For open-loop tests, record scheduled, started, dropped, and completed requests so a saturated load generator does not mask queueing delay.
- **Little's Law cross-check (`L = λW`):** Cross-check steady-state concurrency (`L`), throughput (`λ`), and mean latency (`W`). Large disagreements expose mismatched measurement boundaries, dropped work, or non-steady-state distortion.
- **Before/after equivalence and noise:** Compare measured shifts against run-to-run variation and check sensitivity to binary layout or environment before attributing small shifts to one site. To claim no material difference, pre-specify an acceptable margin and support it with a confidence interval or equivalence test rather than a non-significant p-value alone.
- **Twyman's law audit:** When a gain or regression looks unexpectedly large, audit instrumentation overhead, caching, dead-code elimination, and request routing before attributing the shift to a single factor.

## USE and Thread State Analysis (TSA) breakdown

- **USE resource inventory:** Check utilization, saturation, and errors across physical and software resources on the path—CPU, memory, disk, network, connection pools, and cgroup limits. Include recoverable errors and retries because they degrade latency without always surfacing as failed requests.
- **TSA primary wait states (investigate largest to smallest):**
  - **Executing:** On-CPU user time, kernel time, or lock spinning.
  - **Runnable:** Waiting in the OS run queue due to CPU saturation or scheduling limits.
  - **Anonymous paging:** Blocked waiting for swapped-out anonymous memory residency.
  - **Lock:** Blocked on synchronization primitives (mutexes, rwlocks, semaphores).
  - **Idle:** Waiting for work (expected when load is low).
  - **Sleeping:** Remaining waits such as disk/network I/O, file page-ins, or timers.
