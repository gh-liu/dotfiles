# Reviewing design artifacts

Focused checks for proposals, specs, and implementation plans in [critical review](../SKILL.md).

## Match scrutiny to artifact maturity

- **Proposal**: Test whether the stated problem is real, key assumptions hold, and simpler alternatives were considered. State your interpretation only if it affects a finding. Do not demand file-level details, code paths, or test results from an early proposal.
- **Spec**: Check whether observable pass criteria reject plausible near-misses and leave room for valid alternative implementations. A spec cannot establish that an implementation obeys it; missing pass criteria are a contract gap, not an implementation defect.
- **Implementation plan**: Check change boundaries, dependency order, unresolved design decisions, rollback or migration risks, and how each step will be verified. A plan cannot establish that those checks have already passed.
- **Upstream gaps**: If the upstream problem, acceptance criteria, or external contract is missing or contradictory, report the gap instead of inventing one.
- **Unwritten conventions**: Escalate findings that rely on unwritten team conventions rather than silently dropping or asserting them as hard rules.

## Examples

**Necessity check.** When a proposal adds a strategy registry for two static implementations called from one site, flag that a direct map or branch removes the indirection without losing the needed choice.

**Plan is not proof.** A plan stating *"add tests later"* cannot support a claim that the change is verified. Report the missing check instead of treating the plan as verification evidence.
