---
name: critical-review
description: Assess a claim or work product for material issues without editing it. Use when reviewing an argument, proposal, spec, plan, commit, diff, or configuration change for defects, risks, unnecessary complexity, or missing evidence. Skip neutral code walkthroughs and checklist sign-off.
metadata:
  kind: strategy
  uses: code-reading, problem-definition
---

# Critical review

Assess a claim, design artifact, or code change against its goals, constraints, and supporting evidence without modifying it. Match scrutiny to the artifact's maturity and risk. Skip neutral walkthroughs of existing code and requests limited to verifying a fixed acceptance checklist.

## Establish the review target

- Review the requested target as presented, including ideas, proposals, or conclusions with no file or diff.
- Identify the latest effective goals, constraints, contracts, and comparison baseline.
- For working-tree reviews, inspect staged, unstaged, and untracked files in scope. For explicit commits, diffs, or working-tree changes, report and stop if there are no changes in scope. For code or config reviews, trace affected callers and reachable paths before concluding a risk.
- State the review's isolation boundary (fresh independent audit vs. same-context review) whenever independence affects confidence.

## Match evidence to the claim

| Artifact | Primary focus |
| --- | --- |
| Claim or conclusion | Premises, inference steps, counterexamples, and scope of supporting evidence |
| Proposal | Whether the problem is real, key assumptions hold, and added complexity is justified |
| Spec or contract | Whether observable criteria reject plausible near-misses without leaking implementation |
| Implementation plan | Change boundaries, dependency order, unresolved decisions, and checkability |
| Code or config change | Reachable triggers, baseline vs. post-change behavior, invariants, and test sensitivity |

- For non-trivial code or configuration diffs, follow [code changes](references/code-changes.md).
- For proposals, specs, or implementation plans, follow [design artifacts](references/design-artifacts.md).

## Challenge material findings

- Look for both supporting and refuting evidence. Ask what would break if a proposed element or change were omitted or replaced with a simpler existing mechanism.
- For behavior defects, trace a reachable trigger to its concrete consequence and check whether the baseline already exhibits the behavior.
- Try to disprove each material finding against upstream guards, caller guarantees, counterexamples, or tests. Drop refuted findings; keep unresolved reachability as an unverified risk.
- Check whether cited tests would actually fail if the claimed defect were present.

## Report by impact

- Lead with the target, applicable baseline, overall verdict, and any missing or stale evidence limiting the conclusion.
- Order findings by impact. When reporting multiple findings, assign stable IDs (`F1`, `F2`, ...) and retain them on follow-up.
- Anchor each finding to a specific claim or `file:line`, explain the evidence and consequence, and suggest the smallest correction.
- Separate confirmed defects, unverified risks, and optional preferences. State explicitly when no material issues emerge.

## Examples

**Refute before reporting.** A diff dereferences a nullable `tenantId` inside a handler. Check upstream middleware and the pre-change baseline first: if middleware already rejects missing `tenantId`, drop the finding; if the baseline already failed on the same reachable input under the same constraints, report it as a pre-existing risk. If the diff removed an upstream guard that made the path reachable, report it as newly exposed by the change.

References: Karl E. Wiegers, *Peer Reviews in Software*; Google Engineering Practices, *The Code Reviewer's Guide*; Titus Winters et al., *Software Engineering at Google*; Alberto Bacchelli and Christian Bird, *Expectations, Outcomes, and Challenges of Modern Code Review*.
