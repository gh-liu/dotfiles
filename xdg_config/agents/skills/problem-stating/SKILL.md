---
name: problem-stating
description: State a software problem independently of any proposed implementation before arguing for a fix or design. Use when framing why a defect, deficit, or change matters after the issue is understood, rather than when requirements are still ambiguous, for drafting or polishing general documents, or for git commits and commit messages.
metadata:
  kind: strategy
---

# Problem stating

State what is wrong or missing independently of any proposed change before arguing for a solution, so readers can validate the problem and compare alternative fixes instead of evaluating a tautology. Skip this framing for trivial, self-evident edits where one summary line suffices.

## Apply the independence test

- Lead with the observable failure, deficit, or unmet need—what happens, under which minimal preconditions or inputs, and which callers or invariants break—contrasted against the expected behavior any valid solution must satisfy.
- Delete the proposed fix mentally before finalizing: if the problem statement stops making sense under a different implementation, rewrite it without internal function names, file paths, or patch mechanics (unless they are part of the public contract or external trigger).
- Keep observed symptoms separate from inferred root cause and from the proposed solution, and name upstream or scope boundaries explicitly when part of the symptom lies outside the change.
- In the solution section, explain how the change satisfies the stated correctness conditions instead of paraphrasing the diff line by line.

## Examples

**Solution-leaking vs. independent problem.** Instead of *"Problem: `buildFileUrl()` concatenates paths without calling `encodeSegment()`"*, write *"Problem: Opening tracked files whose paths contain `#` or `?` prints `Invalid URL` and opens an empty view; paths containing `%20` decode to spaces and fail with `path not found`."*

**Correctness condition before mechanism.** Instead of *"Add a cache TTL of 60 seconds"*, state *"Repeated reads within one minute hit the upstream API and trigger rate limits; a valid fix bounds upstream requests per key without serving data older than one minute."*

**Symptom vs. cause.** State *"Problem: Retrying a timed-out checkout charges the card twice"* separately from *"Cause: The retry request generates a new idempotency key"*, so reviewers can agree on the defect even if they prefer a different fix.

References: Leslie Lamport, *State the Problem Before Describing the Solution* (ACM SIGSOFT SEN 1978); Pieter Hintjens, *Social Architecture* (C4).
