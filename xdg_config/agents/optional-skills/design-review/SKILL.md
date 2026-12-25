---
name: design-review
description: Review a design artifact without editing it. Use when assessing a proposal, spec, or implementation plan for whether the problem is real, the assumptions hold, the contract rejects near-misses, or the plan can be verified. Skip code diffs, commits, and pull requests.
metadata:
  kind: strategy
---

# Design review

Review a design artifact against its requirements and constraints. The object is the proposal, spec, or plan, not the later code change. Report concrete defects, unnecessary complexity, and missing checks without editing the artifact.

## Establish the review scope

- Review the requested artifact as it stands. Identify the requirements, contracts, and active decisions that constrain it.
- Match the evidence to the artifact. A proposal can support claims about the problem and assumptions. A spec can support claims about the published contract. A plan can support claims about change order and checks.
- State the review's isolation boundary (fresh independent audit vs. same-context self-review) and never present self-review as independent verification.
- For each proposed element, ask what would break if it were omitted or replaced with a simpler alternative.

## Review the design artifact

- For a proposal, test whether the problem is real and the assumptions hold. State your interpretation only if it affects a finding. Do not require file-level details, code paths, or test results from an early proposal.
- For a spec, check whether observable criteria reject plausible near-misses. A spec cannot establish that an implementation obeys it. Missing pass criteria are a contract gap, not an implementation defect.
- For an implementation plan, check change boundaries, unresolved design decisions, and how each step will be verified. A plan cannot establish that those checks have passed.
- If the upstream problem, acceptance criteria, or contract is missing or contradictory, report the gap instead of inventing them.

## Report actionable findings by severity

- Lead with the overall judgment so the author knows whether the design is ready or blocked.
- Order findings by impact. Anchor each to a specific claim. For a flawed argument, identify the unsupported premise or inference. Suggest the smallest correction.
- Try to disprove each material finding. Drop refuted findings. If the evidence is incomplete, report the missing evidence. Keep optional suggestions separate from blocking defects.
- Escalate findings that rely on unwritten team conventions rather than contesting or dropping them silently.

## Examples

**Necessity check.** When a proposal adds a strategy registry for two static implementations called from one site, flag that a direct map or branch removes the indirection without losing the needed choice.

**Plan is not proof.** A plan that says "add tests later" cannot support a claim that the change is verified. Report the missing check instead of treating the plan as evidence.

References: Karl E. Wiegers, *Peer Reviews in Software*; John Ousterhout, *A Philosophy of Software Design*.
