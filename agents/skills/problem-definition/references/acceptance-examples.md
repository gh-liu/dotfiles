# Problem definition and acceptance examples

Extended contrasts for [problem definition](../SKILL.md).

## Solution-shaped request

For *"Move session storage to MongoDB"*, check whether migration is already decided. If it is, clarify which session guarantees must survive the move. If it is a suggestion, use a representative workload to distinguish throughput limits from schema constraints.

## Concrete clarification question

Instead of *"What consistency do you need?"*, ask *"A write succeeds, but the read replica is two seconds behind. Should the next read wait, return stale data, or fail?"*

## Performance target with load and percentile

Instead of *"Optimize query performance"*, write *"With 500 concurrent readers, 10M rows, and warm indexes, client-side p99 latency must stay below 200ms over 10 minutes, with no timeouts."* A run with 98% of requests at 100ms and 2% at 550ms fails (p99 550ms, mean 109ms).
