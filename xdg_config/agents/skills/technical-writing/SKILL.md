---
name: technical-writing
description: Write and revise clear, verifiable technical prose. Use when structuring decision summaries, runbooks, handoffs, PR descriptions, or component contracts around reader needs and checking claims against evidence.
metadata:
  kind: tactic
---

# Technical writing

Technical writing helps a specific audience decide, follow a procedure, or take over work. Organize the document around that goal and make each claim verifiable. For local or single-sentence edits, preserve the original length and meaning.

## Organize by the reader's task

Identify who will read the text and what they need to do afterward. When revising an existing document, preserve its language, technical details, and level of certainty.

- **Making a decision.** State what needs deciding and the recommended option first (or summarize options neutrally when no recommendation is requested), followed by constraints, evidence, trade-offs, and unverified conditions that would flip the choice.
- **Following a procedure.** Put preconditions first and real risks before their step. Order steps for execution, keep commands copyable, and include verification, rollback or recovery for state-changing steps, and failure investigation points.
- **Reviewing a pull request.** Lead the PR description with the change in observable behavior, affected callers, and verification results. Highlight the trade-off or remaining risk that needs the reviewer’s attention.
- **Taking over work.** Lead with current status and impact scope, then completed work, verification results (flagging any results made stale by later edits), remaining tasks, blockers, and durable on-disk artifacts with their persistence state separately from session-only findings.
- **Documenting a component contract.** Record external interfaces, invariants, side effects, error boundaries, and verification commands anchored to exact `file:symbol` references; omit internal loops, variable names, and private helpers. When checking docs against live code, report only concrete divergences rather than summarizing what still matches.

## Keep claims clear and verifiable

- Use concrete subjects, active verbs, and one consistent term per concept; preserve exact identifiers, API names, commands, and quotes, expanding unfamiliar abbreviations on first use.
- Check every claim against available evidence, keeping preconditions, scope, units, and exceptions intact. When revising standalone text without evidence, flag unsupported or ambiguous claims instead of inventing facts, and keep observations, inferences, and recommendations distinct.
- Drop caveats that change no reader decision. Put concrete warnings immediately before the action they affect.

## Examples

**Separate observation, inference, and next step.** Instead of *"Cache invalidation is broken, so retry the request"*, write: *"Logs show this response hit the cache. Stale cache invalidation may explain the outdated data. Retry the same request bypassing the cache and compare both responses."*

**Keep scope and uncertainty intact.** Instead of *"Timeout retries are fixed"*, write: *"The regression test for timeout retries passed. Retry behavior in production still needs verification."*

**Calibrate defensive caveats.** Drop *"Performance may vary depending on environment"* when no decision depends on it; relocate *"Running with `--force` drops local uncommitted state"* right before the command step where the operator chooses flags.

References: ASD Simplified Technical English (ASD-STE100); Joseph M. Williams, *Style: Lessons in Clarity and Grace*; George D. Gopen and Judith A. Swan, *The Science of Scientific Writing* (American Scientist 1990); Barbara Minto, *The Pyramid Principle*.
