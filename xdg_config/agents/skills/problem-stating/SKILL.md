---
name: problem-stating
description: Draft or improve a software problem statement. Use when contrasting an observed symptom with expected behavior, specifying the trigger and impact, and keeping the problem independent of a diagnosis or proposed fix.
metadata:
  kind: strategy
---

# Problem stating

Write or revise a problem statement from confirmed facts. It should tell readers exactly what fails, who is affected, and what should happen instead. Keep the proposed fix and any explanation of the cause separate so the statement stands on its own.

## Describe the observed problem

- Contrast actual and expected behavior at the affected interface. Include the smallest triggering input or precondition and the visible consequence. One sentence may suffice for a self-evident defect.
- State which caller, user, or invariant is affected. If the symptom originates upstream, name the dependency and the behavior still expected of this system.
- Keep an observed symptom separate from an inferred cause. If new evidence overturns the diagnosis, the problem statement should still be accurate.

## Edit out assumptions about the solution

- Remove the solution from the draft. If nothing remains except “we lack X”, describe the observable consequence of lacking X. Omit internal names, paths, and patch details unless they are part of the public contract or trigger.
- When a solution section is requested, explain separately how the fix satisfies the stated correctness conditions. Do not use a diff summary as the problem statement.
- Re-read the draft with a different plausible fix in mind. If that fix would solve the reported issue but not satisfy your wording, the statement still prescribes a mechanism.

## Examples

**Solution-leaking vs. independent problem.** Instead of *"Problem: `buildFileUrl()` concatenates paths without calling `encodeSegment()`"*, write *"Problem: Opening tracked files whose paths contain `#` or `?` prints `Invalid URL` and opens an empty view; paths containing `%20` decode to spaces and fail with `path not found`."*

**A proposed TTL leaves two questions open.** “Cache results for 60 seconds” establishes neither throttling nor a freshness budget. Check what actually fails and how stale data may be. If logs show rate limits but the freshness requirement is unknown, describe the throttled reads and leave that limit open.

**Symptom vs. cause.** State *"Problem: Retrying a timed-out checkout charges the card twice"* separately from *"Cause: The retry request generates a new idempotency key"*, so reviewers can agree on the defect even if they prefer a different fix.

References: Leslie Lamport, *State the Problem Before Describing the Solution* (ACM SIGSOFT SEN 1978); Pieter Hintjens, *Social Architecture* (C4).
