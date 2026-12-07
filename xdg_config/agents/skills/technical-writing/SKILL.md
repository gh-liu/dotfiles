---
name: technical-writing
description: Produce or revise technical prose that readers use to make a decision, follow a procedure, or take over work, such as decision summaries, pull request descriptions, runbooks, guides, incident reports, and handoffs. Use when drafting or revising structured technical documents, or improving wording, clarity, or structure, rather than for commit messages, ADRs, or diagrams.
metadata:
  kind: tactic
---

# Technical writing

Lead technical prose with the judgment, procedure, or status the reader needs most, adding only the background required to act on it. For local or single-sentence edits, skip restructuring and preserve the original length and meaning.

## Organize by the reader's task

Identify who will read the text and what they need to do afterward. When revising an existing document, preserve its language, technical details, and level of certainty.

- **Making a decision.** State what needs deciding and the recommended option first (or summarize options neutrally when no recommendation is requested), followed by constraints, evidence, trade-offs, and unverified conditions that would flip the choice.
- **Following a procedure.** Put preconditions first and real risks before their step. Order steps for execution, keep commands copyable, and include verification, rollback or recovery for state-changing steps, and failure investigation points.
- **Taking over work.** Lead with current status and impact scope, then completed work, verification results (flagging any results made stale by later edits), remaining tasks, blockers, and durable on-disk artifacts with their persistence state separately from session-only findings.

- **Documenting a component contract.** Record external interfaces, invariants, side effects, error boundaries, and verification commands anchored to exact `file:symbol` references; omit internal loops, variable names, and private helpers. When checking docs against live code, report only concrete divergences rather than summarizing what still matches.

## Keep claims clear and verifiable

- Use concrete subjects, active verbs, and one consistent term per concept; preserve exact identifiers, API names, commands, and quotes, expanding unfamiliar abbreviations on first use.
- Check every claim against available evidence, keeping preconditions, scope, units, and exceptions intact. When revising standalone text without evidence, flag unsupported or ambiguous claims instead of inventing facts, and keep observations, inferences, and recommendations distinct.
- Calibrate caveats and capability claims against concrete reader decisions: drop blanket disclaimers that change no action, narrow claims to verified evidence, relocate operational warnings to the exact step where a choice happens, and keep only evidence-backed constraints.

## Examples

**Separate observation, inference, and next step.** Instead of *"Cache invalidation is broken, so retry the request"*, write: *"Logs show this response hit the cache. Stale cache invalidation may explain the outdated data. Retry the same request bypassing the cache and compare both responses."*

**Keep scope and uncertainty intact.** Instead of *"Timeout retries are fixed"*, write: *"The regression test for timeout retries passed. Retry behavior in production still needs verification."*

**Calibrate defensive caveats.** Drop *"Performance may vary depending on environment"* when no decision depends on it; relocate *"Running with `--force` drops local uncommitted state"* right before the command step where the operator chooses flags.

References: ASD Simplified Technical English (ASD-STE100); Joseph M. Williams, *Style: Lessons in Clarity and Grace*; George D. Gopen and Judith A. Swan, *The Science of Scientific Writing* (American Scientist 1990); Barbara Minto, *The Pyramid Principle*.
