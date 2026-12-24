---
name: technical-writing
description: Write a technical explanation for a specific reader. Use when organizing decision summaries, procedures, handoffs, PR descriptions or code-anchored reference notes around the reader’s task and verifying claims against evidence. Skip normative specifications and evolving external API or protocol contracts.
metadata:
  kind: tactic
---

# Technical writing

Technical writing helps a specific audience decide, follow a procedure, or take over work. Organize the document around that goal and make each claim verifiable. For local or single-sentence edits, preserve the original length and meaning.

## Organize by the reader's task

Identify who will read the text and what they need to do afterward. When revising an existing document, preserve its language, technical details, and level of certainty.

- **Making a decision.** Lead with the decision and the reason for the recommendation. Compare options under the same constraints. If the reader asked for a neutral comparison or the evidence cannot support a choice, show the trade-offs and what would settle them.
- **Following a procedure.** Order steps for execution, put prerequisites first and keep commands copyable. For each state change, describe the success signal and when to stop, investigate or recover. If retries could duplicate an effect, explain how to check whether the operation succeeded.
- **Reviewing a pull request.** Lead the PR description with the change in observable behavior, affected callers, and verification results. Highlight the trade-off or remaining risk that needs the reviewer’s attention.
- **Taking over work.** Lead with current status and impact scope, then completed work, verification results (flagging any results made stale by later edits), remaining tasks, blockers, and durable on-disk artifacts with their persistence state separately from session-only findings.
- **Documenting existing module behavior.** Record the current external interfaces, invariants, side effects, error boundaries, and verification commands anchored to exact `file:symbol` references. Omit internal loops, variable names, and private helpers. Do not invent missing defaults or new normative clauses. When checking docs against live code, report only concrete divergences rather than summarizing what still matches.

## Keep claims clear and verifiable

- Use concrete subjects, active verbs, and one consistent term per concept; preserve exact identifiers, API names, commands, and quotes, expanding unfamiliar abbreviations on first use.
- Check every claim against available evidence, keeping preconditions, scope, units, and exceptions intact. When revising standalone text without evidence, flag unsupported or ambiguous claims instead of inventing facts, and keep observations, inferences, and recommendations distinct.
- Drop caveats that change no reader decision. Put concrete warnings immediately before the action they affect.

## Examples

**Separate observation, inference, and recommendation.** “Logs show this read hit the cache. Stale data could explain the discrepancy. Repeat the same read with the cache bypassed and compare the responses.”

**Keep scope and uncertainty intact.** Instead of *"Timeout retries are fixed"*, write: *"The regression test for timeout retries passed. Retry behavior in production still needs verification."*

**Calibrate defensive caveats.** Drop *"Performance may vary depending on environment"* when no decision depends on it; relocate *"Running with `--force` drops local uncommitted state"* right before the command step where the operator chooses flags.

References: ASD Simplified Technical English (ASD-STE100); Joseph M. Williams, *Style: Lessons in Clarity and Grace*; George D. Gopen and Judith A. Swan, *The Science of Scientific Writing* (American Scientist 1990); Barbara Minto, *The Pyramid Principle*; Microsoft, *Writing Step-by-Step Instructions*.
