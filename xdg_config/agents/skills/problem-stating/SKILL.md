---
name: problem-stating
description: State a software problem independently of any proposed implementation before arguing for a fix or design. Use when framing why a defect, deficit, or change matters after the issue is understood, rather than when requirements are still ambiguous, for drafting or polishing general documents, or for git commits and commit messages.
metadata:
  kind: strategy
---

# Problem stating

State what is wrong or missing independently of any proposed change before describing a solution, so readers can judge whether the problem is real and compare alternative fixes instead of evaluating a tautology. Skip this framing for trivial, self-evident edits where a single summary line says everything.

## State the problem independently

- Lead with the observable failure, deficit, or unmet need: what happens, under which preconditions or inputs, and which users, callers, or invariants are affected.
- Run the independence test before finalizing the problem statement: delete the proposed fix mentally and check whether the problem description still makes full sense under a completely different implementation.
- Keep internal function names, file paths, and patch mechanics out of the problem statement unless they are part of the public contract or external trigger; put code-level diagnosis in a separate cause or solution section.
- Separate observed facts (error messages, outputs, minimal trigger conditions) from inferred root cause so readers can validate the symptom even if they disagree with the diagnosis.

## Define what any valid solution must satisfy

- State the expected behavior, invariant, or correctness condition that any valid solution must meet before introducing a specific change.
- Contrast observed behavior against expected behavior using a minimal, deterministic trigger or scenario so the gap is verifiable without inspecting the patch.
- Note scope limits or upstream boundaries explicitly when part of a symptom lies outside the change under discussion.

## Align the solution to the problem

- Keep the problem statement separate from the proposed solution so readers can validate the problem independently before weighing the fix.
- Explain how the change satisfies the stated conditions in the solution section rather than paraphrasing the diff line by line.
- Tie any verification evidence directly back to the stated failure and correctness conditions rather than listing unrelated checks.

## Examples

**Solution-leaking problem vs. independent problem.** Instead of *"Problem: `buildFileUrl()` concatenates paths without calling `encodeSegment()`"*, write *"Problem: Opening tracked files whose paths contain `#` or `?` prints `Invalid URL` and opens an empty view; paths containing `%20` decode to spaces and fail with `path not found`."*

**Correctness condition before mechanism.** Instead of *"Add a cache TTL of 60 seconds"*, state *"Repeated reads within one minute hit the upstream API and trigger rate limits; a valid fix bounds upstream requests per key without serving data older than one minute."*

**Observed symptom vs. inferred cause.** State *"Problem: Retrying a timed-out checkout charges the card twice"* separately from *"Cause: The retry request generates a new idempotency key"*, so reviewers can agree on the defect even if they prefer a different fix.

References: Leslie Lamport, *State the Problem Before Describing the Solution* (ACM SIGSOFT SEN 1978); Pieter Hintjens, *Social Architecture* (C4).
